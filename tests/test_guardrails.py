"""Tests for generic declarative guardrails, serial queue, idempotency, image_enhance, and doc import."""

from __future__ import annotations

import asyncio
import importlib.util
import json
from pathlib import Path
from typing import Any

from PIL import Image

from nanomuse.app import NanoMuseApp
from nanomuse.config import GuardrailRule, GuardrailsSettings, Settings, unknown_keys
from nanomuse.guardrails import GuardrailEngine, IdempotencyStore, SerialActionQueue
from nanomuse.llm.mock import MockLLM
from nanomuse.schema import Function, RiskLevel, ToolCall, ToolResult
from nanomuse.sentinel import AuditLog, Sentinel
from nanomuse.tools.base import BaseTool
from nanomuse.tools.guardrails_tool import ActionGuardTool
from nanomuse.tools.image_enhance import ImageEnhance
from nanomuse.ui import HeadlessUI


def test_declarative_guardrail_rules_and_config_schema() -> None:
    raw = {
        "guardrails": {
            "enabled": True,
            "serial_tools": ["record_*", "*__submit_order"],
            "rules": [
                {
                    "id": "confirm-gate",
                    "tool": "confirm_*",
                    "require_fields": ["user_confirmed"],
                    "message": "Explicit user confirmation required.",
                },
                {
                    "id": "recipient-match",
                    "tool": "record_payment",
                    "match_fields": [["recipient", "vendor"]],
                    "exemption_field": "mismatch_confirmed",
                    "message": "Recipient differs from vendor.",
                },
                {
                    "id": "account-choice",
                    "tool": "record_transfer",
                    "require_one_of": {"account": ["checking", "savings"]},
                },
                {
                    "id": "draft-defaults",
                    "tool": "create_draft",
                    "forbid_fields": ["is_preview_only"],
                    "default_fields": {"currency": "USD"},
                },
            ],
        }
    }
    assert unknown_keys(raw) == []
    cfg = GuardrailsSettings.model_validate(raw["guardrails"])
    engine = GuardrailEngine(cfg)

    # require_fields
    r1 = engine.check("erp__confirm_order", {"order_id": "1"})
    assert not r1.allowed
    assert r1.messages == ["Explicit user confirmation required."]
    assert engine.check("erp__confirm_order", {"order_id": "1", "user_confirmed": True}).allowed

    # match_fields + exemption_field
    r2 = engine.check("erp__record_payment", {"recipient": "Alice", "vendor": "Bob"})
    assert not r2.allowed
    assert r2.messages == ["Recipient differs from vendor."]
    assert engine.check(
        "erp__record_payment",
        {"recipient": "Alice", "vendor": "Bob", "mismatch_confirmed": True},
    ).allowed

    # require_one_of
    r3 = engine.check("erp__record_transfer", {"account": ""})
    assert not r3.allowed
    assert engine.check("erp__record_transfer", {"account": "checking"}).allowed

    # forbid_fields + default_fields
    r4 = engine.check("erp__create_draft", {"is_preview_only": True})
    assert not r4.allowed
    r5 = engine.check("erp__create_draft", {"total": 100})
    assert r5.allowed
    assert r5.normalized_args["currency"] == "USD"

    # serial matching
    assert engine.needs_serial("erp__record_payment")
    assert engine.needs_serial("shop__submit_order")
    assert not engine.needs_serial("erp__list_orders")


class _DummyWriteTool(BaseTool):
    name: str = "demo__record_payment"
    description: str = "Dummy mutating tool"
    risk: RiskLevel = RiskLevel.MODERATE
    parameters: dict[str, Any] = {"type": "object", "properties": {}}
    calls: list[dict[str, Any]] = []
    active: int = 0
    max_active: int = 0

    async def execute(self, **kwargs: Any) -> ToolResult:
        self.active += 1
        self.max_active = max(self.max_active, self.active)
        await asyncio.sleep(0.02)
        self.calls.append(dict(kwargs))
        self.active -= 1
        return ToolResult(output="ok")


def test_sentinel_enforces_guardrails_and_serial_queue(tmp_path: Path) -> None:
    settings = Settings(data_dir=tmp_path)
    settings.sentinel.mode = "auto"
    settings.guardrails = GuardrailsSettings(
        enabled=True,
        serial_tools=["record_*"],
        rules=[
            GuardrailRule(
                id="need-evidence",
                tool="record_payment",
                require_fields=["evidence"],
                message="Payment evidence required.",
            )
        ],
    )
    sentinel = Sentinel(
        settings.sentinel, audit=AuditLog(tmp_path / "audit.jsonl"), ui=HeadlessUI()
    )
    sentinel.guardrails = GuardrailEngine(settings.guardrails)
    sentinel.serial_queue = SerialActionQueue()

    tool = _DummyWriteTool(calls=[])
    blocked = asyncio.run(
        sentinel.guard(
            ToolCall(
                id="c1", function=Function(name=tool.name, arguments=json.dumps({"amount": 50}))
            ),
            tool,
        )
    )
    assert blocked.error and "Payment evidence required." in blocked.error
    assert len(tool.calls) == 0

    async def run_concurrent() -> list[ToolResult]:
        payload = json.dumps({"amount": 50, "evidence": "receipt.png"})
        return await asyncio.gather(
            *(
                sentinel.guard(
                    ToolCall(id=f"p{i}", function=Function(name=tool.name, arguments=payload)),
                    tool,
                )
                for i in range(4)
            )
        )

    results = asyncio.run(run_concurrent())
    assert all(not r.error for r in results)
    assert tool.max_active == 1
    assert len(tool.calls) == 4


def test_idempotency_store_and_action_guard_tool(tmp_path: Path) -> None:
    store = IdempotencyStore(tmp_path / "guardrails.db")
    try:
        tool = ActionGuardTool(store=store)
        msg = "Transfer of 250.00 to Acme Corp completed."
        c1 = json.loads(asyncio.run(tool.execute(op="check_duplicate", content=msg)).output)
        assert not c1["duplicate"]

        asyncio.run(
            tool.execute(
                op="record_action",
                kind="payment",
                subject="Acme Corp",
                amount=250.0,
                event_date="2026-12-22",
                content=msg,
                request_key="req-001",
                summary="Paid 250.00",
            )
        )

        c2 = json.loads(asyncio.run(tool.execute(op="check_duplicate", content=msg)).output)
        assert c2["duplicate"] is True
        c3 = json.loads(
            asyncio.run(tool.execute(op="check_duplicate", request_key="req-001")).output
        )
        assert c3["duplicate"] is True

        s1 = json.loads(
            asyncio.run(
                tool.execute(
                    op="record_snapshot", kind="balance", source_system="bank", value=1000.0
                )
            ).output
        )
        assert s1["delta"] is None
        s2 = json.loads(
            asyncio.run(
                tool.execute(
                    op="record_snapshot", kind="balance", source_system="bank", value=1250.0
                )
            ).output
        )
        assert s2["delta"] == 250.0

        a1 = json.loads(
            asyncio.run(
                tool.execute(
                    op="record_audit",
                    action="record_payment",
                    request_key="req-001",
                    subject="Acme Corp",
                    details={"verified": True},
                )
            ).output
        )
        assert a1["ok"] is True
        recent = json.loads(asyncio.run(tool.execute(op="recent_audits", limit=5)).output)
        assert len(recent) == 1
    finally:
        store.close()


def test_image_enhance_and_app_wiring(tmp_path: Path) -> None:
    ws = tmp_path / "workspace"
    ws.mkdir()
    Image.new("RGB", (120, 80), color=(240, 240, 240)).save(ws / "note.png")

    tool = ImageEnhance(workspace=ws)
    res = asyncio.run(tool.execute(path="note.png", scale=2.5, rotate_deg=90))
    assert not res.error
    info = json.loads(res.output)
    assert info["output_size"] == [200, 300]
    assert (ws / info["output"]).is_file()

    bad = asyncio.run(tool.execute(path="../escape.png"))
    assert bad.error

    settings = Settings(data_dir=tmp_path)
    settings.guardrails.enabled = True
    app = NanoMuseApp(settings, ui=HeadlessUI(), llm=MockLLM([]))
    try:
        names = {t.name for t in app.tools}
        assert "image_enhance" in names
        assert "action_guard" in names
        assert app.sentinel.guardrails is not None
        assert app.sentinel.serial_queue is not None
    finally:
        asyncio.run(app.close())


def test_import_persona_docs_script(tmp_path: Path) -> None:
    script_path = Path(__file__).resolve().parents[1] / "scripts" / "import-persona-docs.py"
    spec = importlib.util.spec_from_file_location("import_persona_docs", script_path)
    assert spec is not None and spec.loader is not None
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)

    src = tmp_path / "archive"
    src.mkdir()
    (src / "SOUL.md").write_text("# Persona\nBe concise and direct.\n", encoding="utf-8")
    (src / "USER.md").write_text("User profile.\n", encoding="utf-8")
    (src / "AGENTS.md").write_text("leaked sk-1234567890abcdefghijklmnop\n", encoding="utf-8")

    data_dir = tmp_path / "data"
    dry = mod.import_persona_docs(src, data_dir, dry_run=True)
    assert dry["dry_run"] is True
    assert not (data_dir / "docs" / "SOUL.md").exists()

    report = mod.import_persona_docs(src, data_dir, dry_run=False)
    assert (data_dir / "docs" / "SOUL.md").read_text(encoding="utf-8").startswith("# Persona")
    assert not (data_dir / "docs" / "AGENTS.md").exists()
    assert any(s["doc"] == "agents" and s["reason"] == "contains_secret" for s in report["skipped"])
    assert not list(src.glob("*.bak"))
