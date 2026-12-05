"""Shared types for contract 2 (owner: Khushbu).

Money is always a decimal string, never a JSON number (AGENTS.md rule 4). The server always sends exactly
two places ("90.00"); a spoken amount coming in may have 0–2 ("90", "90.5") and becomes two places before
any logic. Quantities are whole numbers of 1 or more, as in contract 1 (contracts/agent-events.schema.json).
Times are ISO 8601 with the India offset (+05:30).
"""
from decimal import Decimal
from typing import Annotated, Literal

from pydantic import AfterValidator, BaseModel, ConfigDict, Field, StringConstraints

Money = Annotated[
    str,
    StringConstraints(pattern=r"^-?\d+\.\d{2}$"),
    Field(description='Decimal string, 2 places, e.g. "90.00". May be negative (an advance).'),
]
"""Any amount the server sends."""

def _two_places(amount: str) -> str:
    """The pattern has already allowed only ASCII digits with at most 2 places, so this is exact."""
    return f"{Decimal(amount):.2f}"


AmountIn = Annotated[
    str,
    StringConstraints(pattern=r"^[0-9]+(\.[0-9]{1,2})?$"),
    AfterValidator(_two_places),
    Field(
        description='Decimal string, not negative, 0 to 2 places as spoken: "50" is 50.00, "50.5" is 50.50. Made '
        "2 places before any logic. No sign, exponent, commas, spaces or currency sign.",
    ),
]
"""An amount someone spoke, sent in by the worker (P6: models often drop the paise)."""

Qty = Annotated[int, Field(ge=1, description="Whole number, 1 or more (contract 1).")]
Stock = Annotated[int, Field(description="Whole number; below zero when more was sold than was on record.")]

Payment = Literal["cash", "credit"]
Role = Literal["owner", "helper"]
Language = Literal["hi", "ta", "te", "en"]

HoldReason = Literal["credit_over_limit", "unusual_rate", "unknown_customer"]
"""Why a helper's sale waits for the owner (contract 4)."""

WarningCode = Literal[
    "low_stock",
    "out_of_stock",
    "likely_duplicate",
    "advance",
    "credit_over_limit",
    "unusual_rate",
    "unknown_customer",
]
"""Said out loud, never blocking. The last three appear here when the owner breaks a rule (Q9)."""


class Strict(BaseModel):
    """Unknown fields are refused, so a typo in a tool call fails loudly instead of being ignored."""

    model_config = ConfigDict(extra="forbid")


class RuleWarning(Strict):
    code: WarningCode
    message: str = Field(description="One short English sentence the agent can say in the caller's language.")


class ErrorBody(BaseModel):
    """Every error answer: `{"detail": "<code>"}`. The code never contains spaces."""

    detail: str = Field(examples=["not_member"])


class Ok(Strict):
    ok: Literal[True] = True
