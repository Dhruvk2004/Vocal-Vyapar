"""One customer's statement (S28, P6, PR 19), on the seeded test database.

Seed numbers used: Meena didi owes 550.00 of 600.00 from the opening entry; Ravi anna owes nothing. The
fixture sale (2 water bottles + 5 Parle-G) is 90.00. The owner has no name, so entries read "Owner"; Ramu is
the helper.
"""
from datetime import datetime, timedelta
from decimal import Decimal

from app.models import Customer, Shop
from tests.conftest import OWNER_UID

FIXTURE = [{"product_id": "p-water-1l", "qty": 2}, {"product_id": "p-parleg", "qty": 5}]  # 90.00
WATER_AND_PARLE = [{"name": "Water bottle 1 L", "qty": 2}, {"name": "Parle-G", "qty": 5}]


def statement(api, customer_id="c-meena", token="owner-email"):
    response = api.call("GET", f"/customers/{customer_id}/ledger", token=token)
    assert response.status_code == 200, response.text
    body = response.json()
    times = [datetime.fromisoformat(line.pop("time")) for line in body["lines"]]
    assert all(t.utcoffset() == timedelta(hours=5, minutes=30) for t in times)
    assert times == sorted(times)  # oldest first
    return body


def sale(api, draft_id, items=FIXTURE, customer_id="c-meena", payment="credit", user=OWNER_UID):
    body = {"draft_id": draft_id, "customer_id": customer_id, "items": items, "payment": payment}
    return api.tool("commit", body, user=user).json()


def pay(api, draft_id, amount, customer_id="c-meena"):
    body = {"draft_id": draft_id, "customer_id": customer_id, "amount": amount}
    return api.tool("record_payment", body, user=OWNER_UID).json()


def test_a_fresh_seed_shows_the_opening_due_only(api):
    assert statement(api) == {
        "id": "c-meena", "name": "Meena didi", "due": "550.00", "limit": "600.00",
        "lines": [
            {"txn_id": "t-opening-shop-demo", "kind": "opening", "amount": "550.00", "items": [],
             "entered_by": "Owner", "approved_by": None, "running_due": "550.00"},
        ],
    }


def test_opening_then_a_credit_sale_then_a_payment_add_up(api):
    sold = sale(api, "d-1")  # the owner's own over-limit sale saves with a warning: 640.00
    paid = pay(api, "d-2", "200")  # 440.00
    body = statement(api)
    assert body["due"] == "440.00"
    assert [(l["txn_id"], l["kind"], l["amount"], l["items"], l["running_due"]) for l in body["lines"]] == [
        ("t-opening-shop-demo", "opening", "550.00", [], "550.00"),
        (sold["txn_id"], "sale", "90.00", WATER_AND_PARLE, "640.00"),
        (paid["txn_id"], "payment", "200.00", [], "440.00"),
    ]


def test_an_undo_is_its_own_line_and_puts_the_due_back(api):
    paid = pay(api, "d-1", "100.00")  # 450.00
    undone = api.tool("undo_last", {}, user=OWNER_UID).json()  # 550.00 again
    lines = statement(api)["lines"]
    assert [(l["txn_id"], l["kind"], l["amount"], l["running_due"]) for l in lines] == [
        ("t-opening-shop-demo", "opening", "550.00", "550.00"),
        (paid["txn_id"], "payment", "100.00", "450.00"),
        (undone["reversal_txn_id"], "undo", "100.00", "550.00"),
    ]


def test_an_undone_sale_shows_what_was_undone(api):
    sold = sale(api, "d-1", items=[{"product_id": "p-maggi", "qty": 1}], customer_id="c-ravi")
    undone = api.tool("undo_last", {}, user=OWNER_UID).json()
    lines = statement(api, "c-ravi")["lines"]
    assert [(l["txn_id"], l["kind"], l["items"], l["running_due"]) for l in lines] == [
        (sold["txn_id"], "sale", [{"name": "Maggi", "qty": 1}], "14.00"),
        (undone["reversal_txn_id"], "undo", [{"name": "Maggi", "qty": 1}], "0.00"),
    ]


def test_a_cash_sale_to_the_customer_is_listed_without_changing_the_due(api):
    sold = sale(api, "d-1", items=[{"product_id": "p-maggi", "qty": 2}], payment="cash")
    lines = statement(api)["lines"]
    assert (lines[-1]["txn_id"], lines[-1]["kind"], lines[-1]["amount"], lines[-1]["running_due"]) == (
        sold["txn_id"], "sale", "28.00", "550.00",
    )


def test_a_helpers_approved_sale_names_both_people(api):
    held = sale(api, "d-1", user="uid-ramu")  # 640.00 > 600.00: held for the owner
    assert held["status"] == "pending"
    api.call("POST", f"/approvals/{held['approval_id']}/decision", {"decision": "approve"}, "owner-email")
    line = statement(api)["lines"][-1]
    assert (line["kind"], line["entered_by"], line["approved_by"], line["running_due"]) == ("sale", "Ramu", "Owner", "640.00")


def test_a_held_or_rejected_sale_is_not_on_the_statement(api):
    sale(api, "d-1", user="uid-ramu")  # pending
    assert [l["kind"] for l in statement(api)["lines"]] == ["opening"]


def test_a_customer_with_no_opening_due_and_no_entries_has_no_lines(api):
    assert statement(api, "c-ravi") == {"id": "c-ravi", "name": "Ravi anna", "due": "0.00", "limit": "500.00", "lines": []}


def test_an_advance_runs_below_zero(api):
    paid = pay(api, "d-1", "50", customer_id="c-ravi")
    body = statement(api, "c-ravi")
    assert (body["due"], body["lines"][0]["txn_id"], body["lines"][0]["running_due"]) == ("-50.00", paid["txn_id"], "-50.00")


def test_a_helper_cannot_see_a_statement(api):
    response = api.call("GET", "/customers/c-meena/ledger", token="ramu")
    assert (response.status_code, response.json()) == (403, {"detail": "owner_only"})


def test_another_shops_customer_or_an_unknown_one_is_not_found(api):
    with api.db() as session:
        session.add(Shop(id="shop-other", name="Other Store", code="ZZZZZZ", default_credit_limit=Decimal("500.00")))
        session.flush()
        session.add(Customer(id="c-other", shop_id="shop-other", name="Someone", credit_limit=Decimal("500.00")))
        session.commit()
    for customer_id in ("c-other", "c-nobody"):
        response = api.call("GET", f"/customers/{customer_id}/ledger", token="owner-email")
        assert (response.status_code, response.json()) == (404, {"detail": "not_found"})
