"""Declarative pre-execution guardrail engine enforced by Sentinel.

Users define domain-agnostic rules in ``config.toml`` under ``[[guardrails.rules]]``:
- ``require_fields``: block unless every listed argument is present and truthy
- ``forbid_fields``: block when any listed argument is truthy (unless exempted)
- ``require_one_of``: block unless a field's value is in an allowed list
- ``match_fields``: block when two fields disagree (unless exempted)
- ``default_fields``: fill empty/missing arguments with configured defaults
"""

from __future__ import annotations

import fnmatch
import re
from dataclasses import dataclass, field
from typing import Any

from nanomuse.config import GuardrailRule, GuardrailsSettings

_NORM_RE = re.compile(r"[\s\-_()（）【】\[\],，.。]+")


def _normalize(value: Any) -> str:
    return _NORM_RE.sub("", str(value or "").strip()).lower()


def _action_suffix(tool_name: str) -> str:
    lowered = tool_name.strip().lower()
    if "__" in lowered:
        return lowered.split("__", 1)[1]
    if "." in lowered:
        return lowered.split(".", 1)[1]
    return lowered


def _matches_pattern(tool_name: str, pattern: str) -> bool:
    pat = pattern.strip().lower()
    if not pat:
        return False
    full = tool_name.strip().lower()
    suffix = _action_suffix(tool_name)
    return fnmatch.fnmatchcase(full, pat) or fnmatch.fnmatchcase(suffix, pat)


@dataclass
class GuardrailViolation:
    rule_id: str
    message: str


@dataclass
class GuardrailCheckResult:
    allowed: bool
    violations: list[GuardrailViolation] = field(default_factory=list)
    normalized_args: dict[str, Any] = field(default_factory=dict)

    @property
    def messages(self) -> list[str]:
        return [v.message for v in self.violations]


class GuardrailEngine:
    """Evaluates user-configured declarative guardrail rules against tool arguments."""

    def __init__(self, settings: GuardrailsSettings | None = None):
        self.settings = settings or GuardrailsSettings()

    def needs_serial(self, tool_name: str) -> bool:
        if not self.settings.enabled or not self.settings.serial_tools:
            return False
        return any(_matches_pattern(tool_name, pat) for pat in self.settings.serial_tools)

    def check(self, tool_name: str, args: dict[str, Any]) -> GuardrailCheckResult:
        if not self.settings.enabled:
            return GuardrailCheckResult(allowed=True, normalized_args=dict(args))

        normalized = dict(args)
        violations: list[GuardrailViolation] = []

        for idx, rule in enumerate(self.settings.rules):
            if not _matches_pattern(tool_name, rule.tool):
                continue
            self._apply_rule(rule, idx, normalized, violations)

        return GuardrailCheckResult(
            allowed=not violations,
            violations=violations,
            normalized_args=normalized,
        )

    @staticmethod
    def _apply_rule(
        rule: GuardrailRule,
        index: int,
        args: dict[str, Any],
        violations: list[GuardrailViolation],
    ) -> None:
        rule_id = rule.id or f"rule-{index + 1}"
        exempt = bool(rule.exemption_field and args.get(rule.exemption_field))

        for key, default_val in rule.default_fields.items():
            current = args.get(key)
            if current is None or (isinstance(current, str) and not current.strip()):
                args[key] = default_val

        if exempt:
            return

        for req in rule.require_fields:
            if not args.get(req):
                violations.append(
                    GuardrailViolation(
                        rule_id=rule_id,
                        message=rule.message
                        or f"Blocked by guardrail '{rule_id}': missing '{req}'",
                    )
                )

        for forbidden in rule.forbid_fields:
            if args.get(forbidden):
                violations.append(
                    GuardrailViolation(
                        rule_id=rule_id,
                        message=rule.message
                        or f"Blocked by guardrail '{rule_id}': field '{forbidden}' is not allowed",
                    )
                )

        for field_name, allowed_values in rule.require_one_of.items():
            val = str(args.get(field_name) or "").strip()
            if val not in allowed_values:
                choices = ", ".join(allowed_values)
                violations.append(
                    GuardrailViolation(
                        rule_id=rule_id,
                        message=rule.message
                        or f"Blocked by guardrail '{rule_id}': '{field_name}' must be one of [{choices}]",
                    )
                )

        for pair in rule.match_fields:
            if len(pair) != 2:
                continue
            left_key, right_key = pair
            left_raw = args.get(left_key)
            right_raw = args.get(right_key)
            if not left_raw or not right_raw:
                continue
            left_norm = _normalize(left_raw)
            right_norm = _normalize(right_raw)
            if left_norm and right_norm and left_norm != right_norm:
                violations.append(
                    GuardrailViolation(
                        rule_id=rule_id,
                        message=rule.message
                        or f"Blocked by guardrail '{rule_id}': '{left_key}' ({left_raw}) does not match '{right_key}' ({right_raw})",
                    )
                )
