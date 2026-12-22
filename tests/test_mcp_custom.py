"""Tests for personal custom MCP connections: encrypted headers, probe/test, edit, reconnect."""

from __future__ import annotations

import asyncio
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Any

from fastapi.testclient import TestClient

from nanomuse.config import MCPServerSettings, Settings, load_app_settings, unknown_keys
from nanomuse.llm.mock import MockLLM
from nanomuse.server.api import create_app
from nanomuse.server.connections import mcp_header_vault_name
from nanomuse.server.service import MuseService
from nanomuse.tools.mcp_tools import MCPManager, MCPTool


def test_mcp_headers_config_and_unknown_keys() -> None:
    raw = {
        "mcp": {
            "servers": [
                {
                    "name": "my-server",
                    "url": "https://mcp.example.com/mcp",
                    "headers": {
                        "Authorization": "Bearer {{vault:MCP_MY_SERVER_HEADER_AUTHORIZATION}}"
                    },
                }
            ]
        }
    }
    assert unknown_keys(raw) == []
    cfg = MCPServerSettings.model_validate(raw["mcp"]["servers"][0])
    assert cfg.headers["Authorization"].startswith("Bearer {{vault:")


def test_mcp_manager_resolves_headers_and_passes_to_transports(monkeypatch: Any) -> None:
    captured: dict[str, Any] = {}

    @asynccontextmanager
    async def fake_http_client(url: str, *, http_client: Any = None) -> Any:
        captured["streamable_url"] = url
        captured["streamable_headers"] = dict(http_client.headers) if http_client else {}
        yield ("r", "w", None)

    @asynccontextmanager
    async def fake_sse_client(url: str, headers: dict[str, Any] | None = None) -> Any:
        captured["sse_url"] = url
        captured["sse_headers"] = dict(headers or {})
        yield ("r", "w")

    import mcp.client.sse as sse_mod
    import mcp.client.streamable_http as sh_mod

    monkeypatch.setattr(sh_mod, "streamable_http_client", fake_http_client)
    monkeypatch.setattr(sse_mod, "sse_client", fake_sse_client)

    secrets = {"TOK": "super-secret-token"}
    cfg = MCPServerSettings(
        name="my-server",
        url="https://mcp.example.com/mcp",
        headers={"Authorization": "Bearer {{vault:TOK}}", "X-Tenant": "demo"},
    )
    mgr = MCPManager([cfg], resolve=lambda v: _resolve(v, secrets))
    resolved = mgr._resolved(cfg)
    assert resolved.headers == {"Authorization": "Bearer super-secret-token", "X-Tenant": "demo"}

    async def _run() -> None:
        from contextlib import AsyncExitStack

        async with AsyncExitStack() as stack:
            await mgr._open_transport(resolved, "streamable", stack)
        async with AsyncExitStack() as stack:
            await mgr._open_transport(resolved, "sse", stack)

    asyncio.run(_run())
    assert captured["streamable_headers"]["authorization"] == "Bearer super-secret-token"
    assert captured["streamable_headers"]["x-tenant"] == "demo"
    assert captured["sse_headers"]["Authorization"] == "Bearer super-secret-token"


def _resolve(value: Any, secrets: dict[str, str]) -> Any:
    if isinstance(value, str):
        for k, v in secrets.items():
            value = value.replace(f"{{{{vault:{k}}}}}", v)
        return value
    if isinstance(value, dict):
        return {k: _resolve(v, secrets) for k, v in value.items()}
    if isinstance(value, list):
        return [_resolve(v, secrets) for v in value]
    return value


def test_custom_mcp_api_headers_vault_edit_test_reconnect(tmp_path: Path, monkeypatch: Any) -> None:
    """Lifecycle: test -> add (vault headers) -> view (redacted) -> edit keeping secret -> reconnect -> delete."""
    settings = Settings(data_dir=tmp_path)
    settings.server.token = "tok"
    svc = MuseService(settings, llm=MockLLM([]))
    app = svc.app
    api_app = create_app(settings, service=svc)

    seen_headers: list[dict[str, str]] = []

    async def fake_probe(self: MCPManager, cfg: MCPServerSettings) -> dict[str, Any]:
        resolved = self._resolved(cfg)
        seen_headers.append(dict(resolved.headers))
        return {
            "ok": True,
            "transport": "streamable",
            "tools": [{"name": "list_records", "description": "List records"}],
            "tool_count": 1,
            "resources": False,
        }

    async def fake_connect(self: MCPManager) -> list[MCPTool]:
        cfg = self.servers[0]
        resolved = self._resolved(cfg)
        seen_headers.append(dict(resolved.headers))
        return [
            MCPTool(
                name=f"{cfg.name}__list_records",
                description="List records",
                parameters={"type": "object", "properties": {}},
                risk=cfg.risk,
                session=object(),
                server=cfg.name,
                original_name="list_records",
            )
        ]

    monkeypatch.setattr(MCPManager, "probe", fake_probe)
    monkeypatch.setattr(MCPManager, "connect", fake_connect)

    headers = {"Authorization": "Bearer tok"}
    with TestClient(api_app) as client:
        r_test = client.post(
            "/api/connections/mcp/test",
            headers=headers,
            json={
                "name": "my-server",
                "url": "https://mcp.example.com/mcp",
                "headers": {"Authorization": "Bearer secret-123"},
            },
        )
        assert r_test.status_code == 200
        assert r_test.json()["ok"] is True
        assert r_test.json()["tool_count"] == 1
        assert seen_headers[-1]["Authorization"] == "Bearer secret-123"
        assert app.vault.get(mcp_header_vault_name("my-server", "Authorization")) is None

        r_add = client.post(
            "/api/connections/mcp",
            headers=headers,
            json={
                "name": "my-server",
                "url": "https://mcp.example.com/mcp",
                "headers": {"Authorization": "Bearer secret-123"},
                "risk": "sensitive",
            },
        )
        assert r_add.status_code == 200
        vault_key = mcp_header_vault_name("my-server", "Authorization")
        assert app.vault.get(vault_key) == "Bearer secret-123"

        saved = load_app_settings(tmp_path)
        saved_server = saved["mcp"]["servers"][0]
        assert saved_server["headers"]["Authorization"] == f"{{{{vault:{vault_key}}}}}"

        view = r_add.json()
        mcp_row = next(m for m in view["mcp"] if m["name"] == "my-server")
        assert mcp_row["connected"] is True
        assert mcp_row["headers"] == [{"name": "Authorization", "vault": True}]
        assert mcp_row["tool_list"] == [
            {
                "name": "my-server__list_records",
                "original_name": "list_records",
                "description": "List records",
                "risk": "sensitive",
            }
        ]
        assert "secret-123" not in r_add.text

        r_edit = client.post(
            "/api/connections/mcp",
            headers=headers,
            json={
                "name": "my-server",
                "url": "https://mcp.example.com/v2/mcp",
                "headers": {"Authorization": ""},
                "risk": "moderate",
            },
        )
        assert r_edit.status_code == 200
        assert app.vault.get(vault_key) == "Bearer secret-123"
        assert seen_headers[-1]["Authorization"] == "Bearer secret-123"

        r_re = client.post("/api/connections/mcp/my-server/reconnect", headers=headers)
        assert r_re.status_code == 200
        assert seen_headers[-1]["Authorization"] == "Bearer secret-123"

        r_del = client.delete("/api/connections/mcp/my-server", headers=headers)
        assert r_del.status_code == 200
        assert app.vault.get(vault_key) is None
