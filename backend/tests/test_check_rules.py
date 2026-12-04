"""check_rules (P3, PR 10): holds for a helper, warnings for everyone, on the seeded test database.

Seed numbers used here: Meena didi owes 550.00 of a 600.00 limit; Ravi anna owes nothing (500.00 limit);
Parle-G has 9 (reorder at 10), Rice 0 (5), Amul butter 8 (4), Lays 15 (5), Maggi 30 (10) at 14.00.
"""
import itertools
from datetime import datetime, timedelta, timezone
from decimal import Decimal

import pytest
from sqlalchemy import func, select

from app.models import CreditMove, StockMove, Txn, TxnLine
from tests.conftest import OWNER_UID

FIXTURE = [{"product_id": "p-water-1l", "qty": 2}, {"product_id": "p-parleg", "qty": 5}]
PRICES = {"p-maggi": "14.00", "p-parleg": "10.00", "p-water-1l": "20.00", "p-lays": "20.00"}
_ids = itertools.count(1)


def rules(api, items, payment="credit", customer_id="c-meena", user="uid-ramu"):
    response = api.tool("check_rules", {"customer_id": customer_id, "items": items, "payment": payment}, user=user)
    assert response.status_code == 200, response.text
    return response.json()


def codes(body):
    return [w["code"] for w in body["warnings"]]


def save_sale(api, items, customer_id="c-ravi", payment="credit", minutes_ago=1, by="uid-ramu"):
    """A sale already in the ledger, as commit will write it (next PR)."""
    txn_id = f"t-test-{next(_ids)}"
    total = sum(Decimal(PRICES[pid]) * qty for pid, qty in items)
    with api.db.begin() as session:
        session.add(
            Txn(id=txn_id, shop_id="shop-demo", kind="sale", customer_id=customer_id, payment=payment, total=total,
                entered_by=by, at=datetime.now(timezone.utc) - timedelta(minutes=minutes_ago))
        )
        session.flush()
        for pid, qty in items:
            price = Decimal(PRICES[pid])
            session.add(TxnLine(txn_id=txn_id, product_id=pid, name=pid, qty=qty, unit_price=price, line_total=price * qty))
            session.add(StockMove(txn_id=txn_id, product_id=pid, delta=-qty))
        if payment == "credit" and customer_id:
            session.add(CreditMove(txn_id=txn_id, customer_id=customer_id, delta=total))
    return txn_id


def undo(api, txn_id):
    with api.db.begin() as session:
        session.add(Txn(id=f"{txn_id}-undo", shop_id="shop-demo", kind="reversal", reverses_txn_id=txn_id, entered_by="uid-ramu"))


# ---- credit limit ----------------------------------------------------------------------------------


def test_the_fixture_sale_by_a_helper_is_held_over_the_limit(api):
    body = rules(api, FIXTURE)
    assert body["needs_approval"] is True
    assert body["reasons"] == ["credit_over_limit"]
    assert (body["total"], body["due_after"], body["credit_limit"], body["over_by"]) == ("90.00", "640.00", "600.00", "40.00")
    assert body["warnings"] == [{"code": "low_stock", "message": "Parle-G: only 4 left after this sale."}]


def test_the_owners_same_sale_saves_with_a_warning(api):
    body = rules(api, FIXTURE, user=OWNER_UID)
    assert (body["needs_approval"], body["reasons"]) == (False, [])
    assert body["warnings"][0] == {
        "code": "credit_over_limit",
        "message": "Meena didi will owe ₹640.00, ₹40.00 over the ₹600.00 limit.",
    }
    assert codes(body) == ["credit_over_limit", "low_stock"]
    assert body["over_by"] == "40.00"


def test_exactly_at_the_limit_is_not_over(api):
    body = rules(api, [{"product_id": "p-sugar-1kg", "qty": 1}])  # 550 + 50 = 600
    assert (body["needs_approval"], body["due_after"], body["over_by"]) == (False, "600.00", None)


def test_a_cash_sale_to_a_known_customer_has_no_credit_numbers(api):
    body = rules(api, FIXTURE, payment="cash")
    assert (body["needs_approval"], body["due_after"], body["credit_limit"], body["over_by"]) == (False, None, None, None)


def test_a_walk_in_cash_sale_needs_no_customer(api):
    body = rules(api, [{"product_id": "p-maggi", "qty": 1}], payment="cash", customer_id=None)
    assert body == {"needs_approval": False, "reasons": [], "warnings": [], "total": "14.00",
                    "due_after": None, "credit_limit": None, "over_by": None}


def test_credit_needs_a_customer(api):
    response = api.tool("check_rules", {"customer_id": None, "items": FIXTURE, "payment": "credit"})
    assert (response.status_code, response.json()) == (422, {"detail": "credit_needs_customer"})


@pytest.mark.parametrize("customer_id", ["c-nobody", "C-MEENA"])
def test_an_unknown_customer_id_is_404(api, customer_id):
    response = api.tool("check_rules", {"customer_id": customer_id, "items": FIXTURE, "payment": "cash"})
    assert (response.status_code, response.json()) == (404, {"detail": "unknown_customer"})


def test_an_unknown_product_is_404(api):
    response = api.tool("check_rules", {"customer_id": "c-meena", "items": [{"product_id": "p-x", "qty": 1}], "payment": "cash"})
    assert (response.status_code, response.json()) == (404, {"detail": "unknown_product"})


def test_the_due_counts_sales_already_saved(api):
    save_sale(api, [("p-maggi", 10)], customer_id="c-ravi")  # Ravi now owes 140.00
    body = rules(api, [{"product_id": "p-lays", "qty": 1}], customer_id="c-ravi")
    assert body["due_after"] == "160.00"


# ---- unusual rate ----------------------------------------------------------------------------------


@pytest.mark.parametrize("spoken", ["17.50", "10.50", "14.00"])  # Maggi lists at 14.00: 25% either way is fine
def test_a_spoken_price_within_25_percent_is_usual(api, spoken):
    body = rules(api, [{"product_id": "p-maggi", "qty": 1, "unit_price": spoken}], payment="cash")
    assert body["reasons"] == []


@pytest.mark.parametrize("spoken,word", [("17.51", "above"), ("10.49", "below"), ("0.00", "below")])
def test_a_spoken_price_beyond_25_percent_holds_a_helpers_sale(api, spoken, word):
    items = [{"product_id": "p-maggi", "qty": 1, "unit_price": spoken}]
    assert rules(api, items, payment="cash")["reasons"] == ["unusual_rate"]
    owner = rules(api, items, payment="cash", user=OWNER_UID)
    assert owner["needs_approval"] is False
    assert owner["warnings"] == [
        {"code": "unusual_rate", "message": f"Maggi at ₹{spoken} is far {word} the list price of ₹14.00."}
    ]


# ---- new customer (R17) ----------------------------------------------------------------------------


def test_credit_to_a_customer_added_by_voice_goes_to_the_owner(api):
    raju = api.tool("add_customer", {"name": "Raju"}).json()["id"]
    body = rules(api, [{"product_id": "p-maggi", "qty": 1}], customer_id=raju)
    assert (body["reasons"], body["due_after"]) == (["unknown_customer"], "14.00")
    assert rules(api, [{"product_id": "p-maggi", "qty": 1}], customer_id=raju, payment="cash")["reasons"] == []
    owner = rules(api, [{"product_id": "p-maggi", "qty": 1}], customer_id=raju, user=OWNER_UID)
    assert codes(owner) == ["unknown_customer"]
    assert owner["warnings"][0]["message"] == "Raju is a new customer with no sale saved yet."


def test_once_a_sale_is_saved_the_new_customer_is_known(api):
    raju = api.tool("add_customer", {"name": "Raju"}).json()["id"]
    save_sale(api, [("p-maggi", 1)], customer_id=raju, payment="cash", minutes_ago=30)
    assert rules(api, [{"product_id": "p-maggi", "qty": 1}], customer_id=raju)["reasons"] == []


def test_several_breaks_give_several_reasons(api):
    raju = api.tool("add_customer", {"name": "Raju"}).json()["id"]
    body = rules(api, [{"product_id": "p-rice-1kg", "qty": 10, "unit_price": "99.00"}], customer_id=raju)
    assert body["reasons"] == ["credit_over_limit", "unknown_customer", "unusual_rate"]
    assert body["over_by"] == "490.00"


# ---- stock -----------------------------------------------------------------------------------------


def test_selling_what_isnt_there_is_allowed_with_a_warning(api):
    body = rules(api, [{"product_id": "p-rice-1kg", "qty": 1}], payment="cash")
    assert body["needs_approval"] is False
    assert body["warnings"] == [{"code": "out_of_stock", "message": "Rice 1 kg: 0 on record, -1 after this sale."}]


@pytest.mark.parametrize("qty,code", [(3, None), (4, "low_stock"), (8, "out_of_stock")])  # Amul butter: 8 on record, reorder at 4
def test_stock_left_against_the_reorder_level(api, qty, code):
    body = rules(api, [{"product_id": "p-amul-butter", "qty": qty}], payment="cash")
    assert codes(body) == ([code] if code else [])


def test_the_same_product_on_two_lines_is_counted_once(api):
    body = rules(api, [{"product_id": "p-lays", "qty": 5}, {"product_id": "p-maggi", "qty": 1}, {"product_id": "p-lays", "qty": 5}], payment="cash")
    assert body["warnings"] == [{"code": "low_stock", "message": "Lays: only 5 left after this sale."}]


# ---- likely duplicate (Q4) -------------------------------------------------------------------------


def test_the_same_sale_within_10_minutes_is_a_likely_duplicate(api):
    save_sale(api, [("p-maggi", 2)], customer_id="c-ravi", minutes_ago=3)
    body = rules(api, [{"product_id": "p-maggi", "qty": 2}], customer_id="c-ravi")
    assert body["needs_approval"] is False
    assert body["warnings"][0] == {
        "code": "likely_duplicate",
        "message": "The same sale to Ravi anna for ₹28.00 was saved 3 minutes ago.",
    }


def test_items_split_differently_but_equal_are_still_the_same_sale(api):
    save_sale(api, [("p-maggi", 1), ("p-maggi", 1)], customer_id="c-ravi", minutes_ago=2)
    assert "likely_duplicate" in codes(rules(api, [{"product_id": "p-maggi", "qty": 2}], customer_id="c-ravi"))


@pytest.mark.parametrize(
    "items,customer_id,minutes_ago",
    [
        ([{"product_id": "p-maggi", "qty": 3}], "c-ravi", 3),  # other quantity
        ([{"product_id": "p-maggi", "qty": 2}], "c-sharma", 3),  # other customer
        ([{"product_id": "p-maggi", "qty": 2}], "c-ravi", 11),  # too long ago
    ],
)
def test_not_a_duplicate(api, items, customer_id, minutes_ago):
    save_sale(api, [("p-maggi", 2)], customer_id="c-ravi", minutes_ago=minutes_ago)
    assert "likely_duplicate" not in codes(rules(api, items, customer_id=customer_id))


def test_an_undone_sale_is_not_a_duplicate(api):
    undo(api, save_sale(api, [("p-maggi", 2)], customer_id="c-ravi", minutes_ago=3))
    assert "likely_duplicate" not in codes(rules(api, [{"product_id": "p-maggi", "qty": 2}], customer_id="c-ravi"))


def test_two_walk_in_sales_alike_are_a_likely_duplicate(api):
    save_sale(api, [("p-maggi", 2)], customer_id=None, payment="cash", minutes_ago=1)
    body = rules(api, [{"product_id": "p-maggi", "qty": 2}], payment="cash", customer_id=None)
    assert body["warnings"][0]["message"] == "The same sale to a walk-in for ₹28.00 was saved 1 minute ago."


def test_a_sale_saved_seconds_ago_says_just_now(api):
    with api.db.begin() as session:
        session.add(Txn(id="t-now", shop_id="shop-demo", kind="sale", customer_id="c-ravi", payment="credit",
                        total=Decimal("28.00"), entered_by="uid-ramu"))
        session.flush()
        session.add(TxnLine(txn_id="t-now", product_id="p-maggi", name="Maggi", qty=2, unit_price=Decimal("14.00"), line_total=Decimal("28.00")))
    body = rules(api, [{"product_id": "p-maggi", "qty": 2}], customer_id="c-ravi")
    assert body["warnings"][0]["message"].endswith("was saved just now.")


def test_checking_saves_nothing(api):
    rules(api, FIXTURE)
    with api.db() as session:
        assert session.scalar(select(func.count()).select_from(Txn)) == 1  # the seed's opening entry
