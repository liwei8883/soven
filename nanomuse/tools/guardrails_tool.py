"""Generic BaseTool wrapper around IdempotencyStore for dedup, snapshots, and action audits."""

from __future__ import annotations

import json
from typing import Any

from nanomuse.schema import RiskLevel, ToolResult
from nanomuse.tools.base import BaseTool


class ActionGuardTool(BaseTool):
    name: str = "action_guard"
    description: str = (
        "Check duplicate actions (by request_key, content fingerprint, or subject/amount/date), "
        "record completed idempotent actions, compare numeric snapshots, and log structured audits."
    )
    risk: RiskLevel = RiskLevel.SAFE
    store: Any
    parameters: dict[str, Any] = {
        "type": "object",
        "properties": {
            "op": {
                "type": "string",
                "enum": [
                    "check_duplicate",
                    "record_action",
                    "record_snapshot",
                    "record_audit",
                    "recent_audits",
                ],
                "description": "Operation to perform",
            },
            "kind": {"type": "string", "default": "action"},
            "subject": {"type": "string", "default": ""},
            "amount": {"type": "number"},
            "event_date": {"type": "string", "default": ""},
            "ref_id": {"type": "string", "default": ""},
            "content": {"type": "string", "default": ""},
            "request_key": {"type": "string", "default": ""},
            "summary": {"type": "string", "default": ""},
            "source_system": {"type": "string", "default": "default"},
            "value": {"type": "number"},
            "action": {"type": "string", "default": ""},
            "source": {"type": "string", "default": ""},
            "details": {"type": "object"},
            "limit": {"type": "integer", "default": 20},
        },
        "required": ["op"],
    }

    async def execute(self, op: str = "", **kwargs: Any) -> ToolResult:
        if op == "check_duplicate":
            match = self.store.check_duplicate(
                kind=str(kwargs.get("kind") or "action"),
                subject=str(kwargs.get("subject") or ""),
                amount=kwargs.get("amount"),
                event_date=str(kwargs.get("event_date") or ""),
                ref_id=str(kwargs.get("ref_id") or ""),
                content=str(kwargs.get("content") or ""),
                request_key=str(kwargs.get("request_key") or ""),
            )
            return ToolResult(
                output=json.dumps(
                    {
                        "duplicate": match.duplicate,
                        "reason": match.reason,
                        "existing_request_key": match.existing_request_key,
                        "existing_summary": match.existing_summary,
                    },
                    ensure_ascii=False,
                    indent=2,
                )
            )
        if op == "record_action":
            self.store.record_action(
                kind=str(kwargs.get("kind") or "action"),
                subject=str(kwargs.get("subject") or ""),
                amount=float(kwargs.get("amount") or 0.0),
                event_date=str(kwargs.get("event_date") or ""),
                ref_id=str(kwargs.get("ref_id") or ""),
                content=str(kwargs.get("content") or ""),
                request_key=str(kwargs.get("request_key") or ""),
                summary=str(kwargs.get("summary") or ""),
            )
            return ToolResult(output=json.dumps({"ok": True}))
        if op == "record_snapshot":
            if kwargs.get("value") is None:
                return ToolResult.fail("record_snapshot requires value")
            snap = self.store.record_snapshot(
                kind=str(kwargs.get("kind") or "metric"),
                source_system=str(kwargs.get("source_system") or "default"),
                value=float(kwargs["value"]),
            )
            return ToolResult(
                output=json.dumps(
                    {
                        "kind": snap.kind,
                        "source_system": snap.source_system,
                        "value": snap.value,
                        "previous_value": snap.previous_value,
                        "delta": snap.delta,
                    },
                    ensure_ascii=False,
                    indent=2,
                )
            )
        if op == "record_audit":
            audit_id = self.store.record_audit(
                action=str(kwargs.get("action") or kwargs.get("kind") or "action"),
                request_key=str(kwargs.get("request_key") or ""),
                source=str(kwargs.get("source") or ""),
                subject=str(kwargs.get("subject") or ""),
                details=kwargs.get("details"),
            )
            return ToolResult(output=json.dumps({"ok": True, "audit_id": audit_id}))
        if op == "recent_audits":
            rows = self.store.recent_audits(limit=int(kwargs.get("limit") or 20))
            return ToolResult(
                output=json.dumps(
                    [
                        {
                            "id": r.id,
                            "action": r.action,
                            "request_key": r.request_key,
                            "source": r.source,
                            "subject": r.subject,
                            "created_at": r.created_at,
                        }
                        for r in rows
                    ],
                    ensure_ascii=False,
                    indent=2,
                )
            )
        return ToolResult.fail(f"unsupported op: {op}")
