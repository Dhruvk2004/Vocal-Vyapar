"""commit (P3, PR 11): saved, held, duplicate, idempotent, on the seeded test database.

Seed numbers used: Meena didi owes 550.00 of 600.00; Parle-G 9 on record, Water 24.
"""
from datetime import datetime, timedelta, timezone
from decimal import Decimal

import pytest
from sqlalchemy import func, select

from app import ledger
from app.models import Approval, CreditMove, StockMove, Txn, TxnLine, customer_dues, product_stock
from tests.conftest import OWNER_UID

FIXTURE = [{"product_id": "p-water-1l", "qty": 2}, {"product_id": "p-parleg", "qty": 5}]


def commit(api, draft_id, items=FIXTURE, payment="credit", customer_id="c-meena", user=OWNER_UID, **extra):
    body = {"draft_id": draft_id, "customer_id": customer_id, "items": items, "payment": payment, **extra}
    return api.tool("commit", body, user=user)


def count(api, model):
    with api.db() as session:
        return session.scalar(select(func.count()).select_from(model))


def due(api, customer_id):
    with api.db() as session:
        return session.scalar(select(customer_dues.c.due).where(customer_dues.c.customer_id == customer_id))


def stock(api, product_id):
    with api.db() as session:
        return session.scalar(select(product_stock.c.stock).where(product_stock.c.product_id == product_id))


# ---- saved -----------------------------------------------------------------------------------------


def test_the_owners_credit_sale_is_saved_with_every_move(api):
    response = commit(api, "d-1")
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["status"] == "saved" and body["txn_id"].startswith("t-")
    assert (body["total"], body["payment"], body["customer_balance"]) == ("90.00", "credit", "640.00")
    assert [w["code"] for w in body["warnings"]] == ["credit_over_limit", "low_stock"]

    with api.db() as session:
        txn = session.get(Txn, body["txn_id"])
        assert (txn.kind, txn.customer_id, txn.entered_by, txn.draft_id, txn.total) == ("sale", "c-meena", OWNER_UID, "d-1", Decimal("90.00"))
        lines = session.scalars(select(TxnLine).where(TxnLine.txn_id == txn.id).order_by(TxnLine.id)).all()
        assert [(l.product_id, l.qty, l.unit_price, l.line_total) for l in lines] == [
            ("p-water-1l", 2, Decimal("20.00"), Decimal("40.00")),
            ("p-parleg", 5, Decimal("10.00"), Decimal("50.00")),
        ]
        moves = session.execute(select(StockMove.product_id, StockMove.delta).where(StockMove.txn_id == txn.id)).all()
        assert sorted(moves) == [("p-parleg", -5), ("p-water-1l", -2)]
        assert session.scalars(select(CreditMove.delta).where(CreditMove.txn_id == txn.id)).all() == [Decimal("90.00")]
    assert (due(api, "c-meena"), stock(api, "p-parleg"), stock(api, "p-water-1l")) == (Decimal("640.00"), 4, 22)


def test_a_cash_sale_moves_stock_but_not_the_due(api):
    body = commit(api, "d-1", payment="cash").json()
    assert (body["customer_balance"], due(api, "c-meena"), stock(api, "p-parleg")) == ("550.00", Decimal("550.00"), 4)
    assert count(api, CreditMove) == 6 - 2  # the seed's opening dues only (4 customers owe something)


def test_a_walk_in_cash_sale_has_no_customer_balance(api):
    body = commit(api, "d-1", items=[{"product_id": "p-maggi", "qty": 1}], payment="cash", customer_id=None).json()
    assert (body["status"], body["total"], body["customer_balance"], body["warnings"]) == ("saved", "14.00", None, [])


def test_a_helpers_sale_within_the_rules_saves_straight_away(api):
    body = commit(api, "d-1", items=[{"product_id": "p-maggi", "qty": 1}], customer_id="c-ravi", user="uid-ramu").json()
    assert (body["status"], body["customer_balance"]) == ("saved", "14.00")
    with api.db() as session:
        assert session.get(Txn, body["txn_id"]).entered_by == "uid-ramu"


def test_a_spoken_price_is_what_gets_saved(api):
    body = commit(api, "d-1", items=[{"product_id": "p-maggi", "qty": 2, "unit_price": "15.00"}], customer_id="c-ravi").json()
    assert body["total"] == "30.00"
    with api.db() as session:
        assert session.scalar(select(TxnLine.unit_price).where(TxnLine.txn_id == body["txn_id"])) == Decimal("15.00")


# ---- held for the owner ----------------------------------------------------------------------------


def test_a_helpers_over_limit_sale_is_held_and_the_ledger_is_untouched(api):
    before = datetime.now(timezone.utc)
    response = commit(api, "d-1", user="uid-ramu")
    body = response.json()
    assert response.status_code == 200
    assert (body["status"], body["reason"], body["reasons"]) == ("pending", "credit_over_limit", ["credit_over_limit"])
    assert body["expires_at"].endswith("+05:30")
    expires = datetime.fromisoformat(body["expires_at"])
    assert timedelta(minutes=1, seconds=55) < expires - before < timedelta(minutes=2, seconds=5)

    assert (count(api, Txn), due(api, "c-meena"), stock(api, "p-parleg")) == (1, Decimal("550.00"), 9)
    with api.db() as session:
        approval = session.get(Approval, body["approval_id"])
        assert (approval.status, approval.helper_id, approval.draft_id, approval.total) == ("pending", "uid-ramu", "d-1", Decimal("90.00"))
        assert approval.lines[1] == {"product_id": "p-parleg", "name": "Parle-G", "qty": 5,
                                     "unit_price": "10.00", "list_price": "10.00", "line_total": "50.00"}


def test_the_held_lines_come_back_exactly(api):
    commit(api, "d-1", items=[{"product_id": "p-maggi", "qty": 3, "unit_price": "0.33"}], payment="cash", user="uid-ramu")
    with api.db() as session:
        approval = session.scalar(select(Approval))
        [line] = ledger.lines_from_json(approval.lines)
    assert (line.unit_price, line.list_price, line.line_total) == (Decimal("0.33"), Decimal("14.00"), Decimal("0.99"))


# ---- the same draft_id again (Q3) ------------------------------------------------------------------


def test_the_same_draft_id_again_returns_the_first_sale_and_saves_nothing_new(api):
    first = commit(api, "d-1").json()
    again = commit(api, "d-1", items=[{"product_id": "p-maggi", "qty": 9}], payment="cash").json()
    assert (again["status"], again["txn_id"], again["total"], again["payment"]) == ("saved", first["txn_id"], "90.00", "credit")
    assert (count(api, Txn), due(api, "c-meena")) == (2, Decimal("640.00"))


def test_the_same_held_draft_again_returns_the_same_approval(api):
    first = commit(api, "d-1", user="uid-ramu").json()
    again = commit(api, "d-1", user="uid-ramu").json()
    assert again == first
    assert count(api, Approval) == 1


def test_two_commits_of_one_draft_at_the_same_moment_save_it_once(api, monkeypatch):
    first = commit(api, "d-1").json()
    real = ledger._earlier
    calls = []

    def missed_it_once(*args):  # the second call reads before the first one's row is visible
        calls.append(1)
        return None if len(calls) == 1 else real(*args)

    monkeypatch.setattr(ledger, "_earlier", missed_it_once)
    again = commit(api, "d-1", confirm_duplicate=True).json()
    assert again["txn_id"] == first["txn_id"]
    assert count(api, Txn) == 2


# ---- likely duplicate (Q4) -------------------------------------------------------------------------


def test_a_likely_duplicate_needs_confirming(api):
    commit(api, "d-1")
    response = commit(api, "d-2")
    assert (response.status_code, response.json()) == (409, {"detail": "confirm_duplicate"})
    assert count(api, Txn) == 2

    body = commit(api, "d-2", confirm_duplicate=True).json()
    assert body["status"] == "saved"
    assert "likely_duplicate" not in [w["code"] for w in body["warnings"]]
    assert (count(api, Txn), due(api, "c-meena")) == (3, Decimal("730.00"))


def test_a_duplicate_is_asked_about_before_a_hold(api):
    commit(api, "d-1", items=[{"product_id": "p-maggi", "qty": 1}], customer_id="c-ravi", user="uid-ramu")
    over = [{"product_id": "p-maggi", "qty": 1, "unit_price": "40.00"}]
    commit(api, "d-2", items=over, customer_id="c-ravi", payment="cash")  # owner, unusual rate: saved with a warning
    assert commit(api, "d-3", items=over, customer_id="c-ravi", payment="cash", user="uid-ramu").json() == {"detail": "confirm_duplicate"}
    assert commit(api, "d-3", items=over, customer_id="c-ravi", payment="cash", user="uid-ramu",
                  confirm_duplicate=True).json()["status"] == "pending"


# ---- what a saved sale changes for the next check --------------------------------------------------


def test_after_a_sale_to_a_new_customer_the_helper_needs_no_approval_for_them(api):
    raju = api.tool("add_customer", {"name": "Raju"}).json()["id"]
    assert commit(api, "d-1", items=[{"product_id": "p-maggi", "qty": 1}], customer_id=raju, user="uid-ramu").json()["status"] == "pending"
    commit(api, "d-2", items=[{"product_id": "p-lays", "qty": 1}], customer_id=raju)  # the owner's first sale to Raju
    assert commit(api, "d-3", items=[{"product_id": "p-maggi", "qty": 1}], customer_id=raju, user="uid-ramu").json()["status"] == "saved"


# ---- errors ----------------------------------------------------------------------------------------


@pytest.mark.parametrize(
    "items,payment,customer_id,code",
    [
        ([{"product_id": "p-x", "qty": 1}], "cash", None, (404, "unknown_product")),
        (FIXTURE, "cash", "c-nobody", (404, "unknown_customer")),
        (FIXTURE, "credit", None, (422, "credit_needs_customer")),
    ],
)
def test_errors_save_nothing(api, items, payment, customer_id, code):
    response = commit(api, "d-1", items=items, payment=payment, customer_id=customer_id)
    assert (response.status_code, response.json()) == (code[0], {"detail": code[1]})
    assert (count(api, Txn), count(api, Approval)) == (1, 0)


@pytest.mark.parametrize("draft_id", ["", "x" * 65])
def test_a_draft_id_is_needed(api, draft_id):
    assert commit(api, draft_id).status_code == 422
