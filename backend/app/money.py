"""Money helpers. Every amount is a Decimal inside the API and a 2-place string on the wire ("90.00").

Never use float for money (AGENTS.md, working rule 4).
"""
from decimal import ROUND_HALF_UP, Decimal

PAISA = Decimal("0.01")


def to_money(value: Decimal | int | str) -> Decimal:
    """Round to paise, half up."""
    return Decimal(str(value)).quantize(PAISA, rounding=ROUND_HALF_UP)


def money_str(value: Decimal | int | str) -> str:
    """Wire format used by every contract: '90.00'."""
    return f"{to_money(value):.2f}"
