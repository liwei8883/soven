"""The agent loop (:mod:`soven.agent.core`) and the hold registry
(:mod:`soven.agent.holds`). ``core`` pulls in the Sentinel and the tools, and the tools
import ``holds``; so ``core`` is loaded on first use rather than here, and
``from soven.agent.holds import Holds`` works from anywhere without a cycle."""

from __future__ import annotations

from typing import TYPE_CHECKING, Any

if TYPE_CHECKING:
    from soven.agent.core import Incoming, MuseAgent

__all__ = ["Incoming", "MuseAgent"]


def __getattr__(name: str) -> Any:
    if name in __all__:
        from soven.agent import core

        return getattr(core, name)
    raise AttributeError(f"module 'soven.agent' has no attribute {name!r}")
