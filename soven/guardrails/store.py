"""Generic serial action queue and SQLite idempotency / dedup / snapshot / audit store."""

from __future__ import annotations

import asyncio
import hashlib
import json
import re
import sqlite3
import time
from collections.abc import Awaitable, Callable
from dataclasses import dataclass
from pathlib import Path
from typing import Any, TypeVar

T = TypeVar("T")

_SPACE_RE = re.compile(r"\s+")


def content_fingerprint(text: str) -> str:
    """Stable SHA-256 fingerprint for whitespace-normalized text deduplication."""
    normalized = _SPACE_RE.sub(" ", (text or "").strip())
    return hashlib.sha256(normalized.encode("utf-8")).hexdigest()


@dataclass
class DedupMatch:
    duplicate: bool
    reason: str = ""
    existing_request_key: str = ""
    existing_summary: str = ""
    recorded_at: float = 0.0


@dataclass
class SnapshotRecord:
    kind: str
    source_system: str
    value: float
    captured_at: float
    previous_value: float | None = None
    delta: float | None = None


@dataclass
class ActionAuditRecord:
    id: int
    action: str
    request_key: str
    source: str
    subject: str
    details_json: str
    created_at: float


class SerialActionQueue:
    """Strict async serial lock preventing parallel duplicate execution for mutating tools."""

    def __init__(self) -> None:
        self._lock = asyncio.Lock()
        self.active_count: int = 0
        self.max_observed_concurrency: int = 0

    async def run_serial(self, task_fn: Callable[[], Awaitable[T]]) -> T:
        async with self._lock:
            self.active_count += 1
            if self.active_count > self.max_observed_concurrency:
                self.max_observed_concurrency = self.active_count
            try:
                return await task_fn()
            finally:
                self.active_count -= 1


class IdempotencyStore:
    """SQLite store for request_key idempotency, content dedup, snapshots, and action audits."""

    def __init__(self, db_path: Path):
        self.db_path = db_path
        db_path.parent.mkdir(parents=True, exist_ok=True)
        self._conn = sqlite3.connect(str(db_path), check_same_thread=False)
        self._conn.row_factory = sqlite3.Row
        self._init_schema()

    def _init_schema(self) -> None:
        with self._conn:
            self._conn.executescript(
                """
                CREATE TABLE IF NOT EXISTS idempotency (
                    request_key TEXT PRIMARY KEY,
                    action TEXT NOT NULL,
                    status TEXT NOT NULL,
                    result_json TEXT NOT NULL,
                    created_at REAL NOT NULL
                );
                CREATE TABLE IF NOT EXISTS dedup_entries (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    kind TEXT NOT NULL,
                    subject TEXT NOT NULL DEFAULT '',
                    amount_cents INTEGER NOT NULL DEFAULT 0,
                    event_date TEXT NOT NULL DEFAULT '',
                    ref_id TEXT NOT NULL DEFAULT '',
                    content_hash TEXT NOT NULL DEFAULT '',
                    request_key TEXT NOT NULL DEFAULT '',
                    summary TEXT NOT NULL DEFAULT '',
                    recorded_at REAL NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_dedup_hash ON dedup_entries(content_hash);
                CREATE INDEX IF NOT EXISTS idx_dedup_composite
                    ON dedup_entries(kind, subject, amount_cents, event_date);
                CREATE TABLE IF NOT EXISTS snapshots (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    kind TEXT NOT NULL,
                    source_system TEXT NOT NULL,
                    value REAL NOT NULL,
                    captured_at REAL NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_snapshots_kind
                    ON snapshots(kind, source_system, captured_at DESC);
                CREATE TABLE IF NOT EXISTS action_audits (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    action TEXT NOT NULL,
                    request_key TEXT NOT NULL DEFAULT '',
                    source TEXT NOT NULL DEFAULT '',
                    subject TEXT NOT NULL DEFAULT '',
                    details_json TEXT NOT NULL DEFAULT '{}',
                    created_at REAL NOT NULL
                );
                """
            )

    def close(self) -> None:
        self._conn.close()

    def get_idempotent(self, request_key: str) -> dict[str, Any] | None:
        row = self._conn.execute(
            "SELECT request_key, action, status, result_json, created_at "
            "FROM idempotency WHERE request_key = ?",
            (request_key,),
        ).fetchone()
        if row is None:
            return None
        return {
            "request_key": row["request_key"],
            "action": row["action"],
            "status": row["status"],
            "result": json.loads(row["result_json"]),
            "created_at": row["created_at"],
        }

    def save_idempotent(
        self, request_key: str, action: str, status: str, result: dict[str, Any]
    ) -> None:
        with self._conn:
            self._conn.execute(
                """
                INSERT INTO idempotency (request_key, action, status, result_json, created_at)
                VALUES (?, ?, ?, ?, ?)
                ON CONFLICT(request_key) DO UPDATE SET
                    status = excluded.status,
                    result_json = excluded.result_json
                """,
                (request_key, action, status, json.dumps(result, ensure_ascii=False), time.time()),
            )

    def check_duplicate(
        self,
        *,
        kind: str = "action",
        subject: str = "",
        amount: float | None = None,
        event_date: str = "",
        ref_id: str = "",
        content: str = "",
        request_key: str = "",
    ) -> DedupMatch:
        if request_key:
            existing = self.get_idempotent(request_key)
            if existing is not None:
                return DedupMatch(
                    duplicate=True,
                    reason="duplicate request_key",
                    existing_request_key=request_key,
                    existing_summary=str(existing["result"].get("summary") or ""),
                    recorded_at=float(existing["created_at"]),
                )
        if content.strip():
            digest = content_fingerprint(content)
            row = self._conn.execute(
                "SELECT request_key, summary, recorded_at FROM dedup_entries "
                "WHERE content_hash = ? ORDER BY id DESC LIMIT 1",
                (digest,),
            ).fetchone()
            if row is not None:
                return DedupMatch(
                    duplicate=True,
                    reason="duplicate content fingerprint",
                    existing_request_key=row["request_key"],
                    existing_summary=row["summary"],
                    recorded_at=float(row["recorded_at"]),
                )
        if subject.strip() and amount is not None and event_date.strip():
            cents = round(float(amount) * 100)
            subj = subject.strip().lower()
            ref = ref_id.strip().lower()
            rows = self._conn.execute(
                "SELECT ref_id, request_key, summary, recorded_at FROM dedup_entries "
                "WHERE kind = ? AND subject = ? AND amount_cents = ? AND event_date = ?",
                (kind, subj, cents, event_date.strip()),
            ).fetchall()
            for row in rows:
                old_ref = row["ref_id"]
                if not ref or not old_ref or ref == old_ref:
                    return DedupMatch(
                        duplicate=True,
                        reason="duplicate subject + amount + date",
                        existing_request_key=row["request_key"],
                        existing_summary=row["summary"],
                        recorded_at=float(row["recorded_at"]),
                    )
        return DedupMatch(duplicate=False)

    def record_action(
        self,
        *,
        kind: str = "action",
        subject: str = "",
        amount: float = 0.0,
        event_date: str = "",
        ref_id: str = "",
        content: str = "",
        request_key: str = "",
        summary: str = "",
    ) -> None:
        digest = content_fingerprint(content) if content.strip() else ""
        cents = round(float(amount) * 100)
        with self._conn:
            self._conn.execute(
                """
                INSERT INTO dedup_entries (
                    kind, subject, amount_cents, event_date, ref_id,
                    content_hash, request_key, summary, recorded_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    kind,
                    subject.strip().lower(),
                    cents,
                    event_date.strip(),
                    ref_id.strip().lower(),
                    digest,
                    request_key.strip(),
                    summary.strip(),
                    time.time(),
                ),
            )
        if request_key.strip():
            self.save_idempotent(
                request_key.strip(),
                kind,
                "completed",
                {"summary": summary.strip(), "amount": amount},
            )

    def record_snapshot(self, kind: str, source_system: str, value: float) -> SnapshotRecord:
        prev_row = self._conn.execute(
            "SELECT value FROM snapshots WHERE kind = ? AND source_system = ? "
            "ORDER BY id DESC LIMIT 1",
            (kind, source_system),
        ).fetchone()
        prev_val = float(prev_row["value"]) if prev_row is not None else None
        now = time.time()
        with self._conn:
            self._conn.execute(
                "INSERT INTO snapshots (kind, source_system, value, captured_at) VALUES (?, ?, ?, ?)",
                (kind, source_system, float(value), now),
            )
        return SnapshotRecord(
            kind=kind,
            source_system=source_system,
            value=float(value),
            captured_at=now,
            previous_value=prev_val,
            delta=(float(value) - prev_val) if prev_val is not None else None,
        )

    def record_audit(
        self,
        *,
        action: str,
        request_key: str = "",
        source: str = "",
        subject: str = "",
        details: dict[str, Any] | None = None,
    ) -> int:
        now = time.time()
        with self._conn:
            cur = self._conn.execute(
                """
                INSERT INTO action_audits (
                    action, request_key, source, subject, details_json, created_at
                ) VALUES (?, ?, ?, ?, ?, ?)
                """,
                (
                    action,
                    request_key,
                    source,
                    subject,
                    json.dumps(details or {}, ensure_ascii=False),
                    now,
                ),
            )
            return int(cur.lastrowid or 0)

    def recent_audits(self, limit: int = 20) -> list[ActionAuditRecord]:
        rows = self._conn.execute(
            "SELECT * FROM action_audits ORDER BY id DESC LIMIT ?", (max(1, limit),)
        ).fetchall()
        return [
            ActionAuditRecord(
                id=int(r["id"]),
                action=str(r["action"]),
                request_key=str(r["request_key"]),
                source=str(r["source"]),
                subject=str(r["subject"]),
                details_json=str(r["details_json"]),
                created_at=float(r["created_at"]),
            )
            for r in rows
        ]
