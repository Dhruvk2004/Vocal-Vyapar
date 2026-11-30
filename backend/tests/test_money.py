from decimal import Decimal

from app.money import money_str, to_money


def test_rounds_half_up_to_paise():
    assert to_money("10.005") == Decimal("10.01")


def test_wire_format_has_two_places():
    assert money_str(90) == "90.00"
    assert money_str("0.1") == "0.10"
