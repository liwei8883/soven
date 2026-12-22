#!/usr/bin/env python3
"""One-way read-only import of personal Markdown docs into nanoMuse ``<data_dir>/docs/``.

Reads ``SOUL.md``, ``USER.md``, ``IDENTITY.md``, ``MEMORY.md``, and ``AGENTS.md`` from any
local directory without ever modifying the source directory. Skips files containing obvious
secrets, respects document byte limits, and preserves ``.bak`` backups via PersonaDocStore.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path
from typing import Any

from nanomuse.persona_docs import DOC_FILENAMES, DOC_MAX_BYTES, PersonaDocStore, contains_secret

_EXCLUDED_SUBPATHS = ("files/", "vault", "passwords", "contacts", "id_card")


def _sha256(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def import_persona_docs(
    source_dir: Path,
    data_dir: Path,
    *,
    dry_run: bool = False,
    include_topics_index: bool = True,
) -> dict[str, Any]:
    """One-way read-only sync from ``source_dir`` into ``data_dir/docs/``."""
    src = source_dir.expanduser().resolve()
    if not src.is_dir():
        raise FileNotFoundError(f"source directory not found: {src}")

    store = PersonaDocStore(data_dir.expanduser().resolve())
    synced: list[dict[str, Any]] = []
    skipped: list[dict[str, Any]] = []

    for doc_key, filename in DOC_FILENAMES.items():
        candidate = src / filename
        if not candidate.is_file():
            skipped.append({"doc": doc_key, "file": filename, "reason": "missing"})
            continue
        raw = candidate.read_text(encoding="utf-8")
        if contains_secret(raw):
            skipped.append({"doc": doc_key, "file": filename, "reason": "contains_secret"})
            continue
        limit = DOC_MAX_BYTES[doc_key]
        raw_bytes = len(raw.encode("utf-8"))
        if raw_bytes > limit:
            skipped.append(
                {
                    "doc": doc_key,
                    "file": filename,
                    "reason": f"exceeds_limit ({raw_bytes} > {limit} bytes)",
                }
            )
            continue

        existing = store.read(doc_key)
        changed = _sha256(existing) != _sha256(raw)
        if changed and not dry_run:
            store.write(doc_key, raw)
        synced.append(
            {
                "doc": doc_key,
                "file": filename,
                "bytes": raw_bytes,
                "changed": changed,
                "written": bool(changed and not dry_run),
            }
        )

    topics_indexed: list[str] = []
    if include_topics_index:
        topics_dir = src / "memory" / "topics"
        if topics_dir.is_dir():
            entries: list[dict[str, Any]] = []
            for p in sorted(topics_dir.glob("*.md")):
                rel = str(p.relative_to(src)).replace("\\", "/")
                if any(bad in rel.lower() for bad in _EXCLUDED_SUBPATHS):
                    continue
                text = p.read_text(encoding="utf-8")
                if contains_secret(text):
                    continue
                first_line = next(
                    (line.lstrip("# ").strip() for line in text.splitlines() if line.strip()),
                    p.stem,
                )
                entries.append(
                    {
                        "name": p.stem,
                        "source": str(p),
                        "title": first_line[:120],
                        "bytes": len(text.encode("utf-8")),
                    }
                )
                topics_indexed.append(p.name)
            if entries and not dry_run:
                index_file = data_dir.expanduser().resolve() / "docs" / "memory-topics-index.json"
                index_file.parent.mkdir(parents=True, exist_ok=True)
                index_file.write_text(
                    json.dumps(entries, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
                )

    return {
        "source": str(src),
        "target_docs": str(data_dir.expanduser().resolve() / "docs"),
        "dry_run": dry_run,
        "synced": synced,
        "skipped": skipped,
        "topics_indexed": topics_indexed,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="One-way read-only import of SOUL/USER/IDENTITY/MEMORY/AGENTS docs into nanoMuse."
    )
    parser.add_argument(
        "--source",
        required=True,
        help="Path to a local directory containing personal Markdown docs (never modified).",
    )
    parser.add_argument(
        "--data-dir",
        default="~/.nanomuse",
        help="Target nanoMuse data_dir (default: ~/.nanomuse).",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Preview what would be imported without writing files.",
    )
    args = parser.parse_args(argv)
    report = import_persona_docs(
        Path(args.source),
        Path(args.data_dir),
        dry_run=args.dry_run,
    )
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
