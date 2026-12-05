"""Spoken amounts as Gemini sends them (P6): "200", "200.5" and "200.50" are the same money as "200.00".

The worker passes on what the model wrote, and the model often drops the paise. The API takes a plain
non-negative decimal with 0–2 places and turns it into 2 places before any logic; what it sends back is
always exactly 2 places. Anything else is still 422 before any logic, and the 422 is logged with the
field's place and the error type, never the value.
"""
import logging

import pytest
from pydantic import TypeAdapter, ValidationError

from app.schemas.common import AmountIn
from tests.conftest import OWNER_UID

AMOUNT = TypeAdapter(AmountIn)


@pytest.mark.parametrize(
    "spoken,money",
    [
        ("200", "200.00"),
        ("200.0", "200.00"),
        ("200.5", "200.50"),
        ("200.50", "200.50"),
        ("0", "0.00"),
        ("007", "7.00"),
        ("10.05", "10.05"),
    ],
)
def test_a_plain_amount_becomes_two_places(spoken, money):
    assert AMOUNT.validate_python(spoken) == money


@pytest.mark.parametrize(
    "bad",
    ["", "-200", "-0.5", "200.123", "200.", ".5", "1e3", "NaN", "inf", "Infinity", " 200", "200 ", "2,000",
     "₹200", "२००", "200.5.0", "+200"],
)
def test_anything_else_is_refused(bad):
    with pytest.raises(ValidationError):
        AMOUNT.validate_python(bad)


def test_a_number_is_still_refused():
    with pytest.raises(ValidationError):
        AMOUNT.validate_python(200)  # money travels as a string (rule 4)


# ---- through the API ----------------------------------------------------------------------------------


def test_a_payment_of_200_without_paise_is_saved_as_200_00(api):
    body = {"draft_id": "d-1", "customer_id": "c-meena", "amount": "200"}
    response = api.tool("record_payment", body, user=OWNER_UID)
    assert response.status_code == 200, response.text
    assert (response.json()["amount"], response.json()["customer_balance"]) == ("200.00", "350.00")


def test_the_same_payment_retried_with_paise_is_the_same_entry(api):
    first = api.tool("record_payment", {"draft_id": "d-1", "customer_id": "c-khan", "amount": "60"}, user=OWNER_UID)
    again = api.tool("record_payment", {"draft_id": "d-1", "customer_id": "c-khan", "amount": "60.00"}, user=OWNER_UID)
    assert again.status_code == 200, again.text
    assert again.json() == first.json()


def test_a_spoken_price_without_paise_prices_the_line(api):
    items = [{"product_id": "p-maggi", "qty": 2, "unit_price": "15"}]  # list price 14.00, within 25%
    response = api.tool("calculate_total", {"items": items})
    assert response.status_code == 200, response.text
    line = response.json()["items"][0]
    assert (line["unit_price"], line["line_total"], response.json()["total"]) == ("15.00", "30.00", "30.00")


def test_a_sale_with_a_spoken_price_without_paise_saves(api):
    body = {"draft_id": "d-1", "customer_id": None, "items": [{"product_id": "p-maggi", "qty": 1, "unit_price": "14"}],
            "payment": "cash"}
    response = api.tool("commit", body, user=OWNER_UID)
    assert response.status_code == 200, response.text
    assert (response.json()["status"], response.json()["total"]) == ("saved", "14.00")


def test_a_payment_with_three_places_is_still_422(api):
    response = api.tool("record_payment", {"draft_id": "d-1", "customer_id": "c-meena", "amount": "200.123"}, user=OWNER_UID)
    assert response.status_code == 422


# ---- 422s say which field failed --------------------------------------------------------------------


def test_a_422_logs_where_and_why_but_never_the_value(api, caplog):
    body = {"draft_id": "d-1", "customer_id": "c-meena", "amount": "-987.654", "tip": "secret-913"}
    with caplog.at_level(logging.INFO, logger="vv.requests"):
        response = api.tool("record_payment", body, user=OWNER_UID)
    assert response.status_code == 422
    lines = [r.getMessage() for r in caplog.records if r.getMessage().startswith("422 ")]
    assert lines == ["422 POST /tools/record_payment body.amount:string_pattern_mismatch body.tip:extra_forbidden"]
    assert not any("987" in r.getMessage() or "secret-913" in r.getMessage() for r in caplog.records)


def test_a_422_still_answers_as_before(api):
    response = api.tool("record_payment", {"draft_id": "d-1", "customer_id": "c-meena", "amount": "abc"}, user=OWNER_UID)
    detail = response.json()["detail"]
    assert (response.status_code, detail[0]["loc"], detail[0]["type"]) == (422, ["body", "amount"], "string_pattern_mismatch")
