"""undo_last and show_bill (P3, PR 13), on the seeded test database.

Seed numbers used: Meena didi owes 550.00 of 600.00; Maggi 30, Lays 15, Parle-G 9.
"""
from datetime import datetime, timedelta, timezone
from decimal import Decimal

from sqlalchemy import func, select, update

from app import ledger
from app.models import Approval, CreditMove, StockMove, Txn, customer_dues, product_stock
from tests.conftest import OWNER_UID

S01 = [{"product_id": "p-maggi", "qty": 2}, {"product_id": "p-lays", "qty": 1}]  # 48.00
FIXTURE = [{"product_id": "p-water-1l", "qty": 2}, {"product_id": "p-parleg", "qty": 5}]  # 90.00


def sale(api, draft_id, items=S01, customer_id=None, payment="cash", user=OWNER_UID, **extra):
    body = {"draft_id": draft_id, "customer_id": customer_id, "items": items, "payment": payment, **extra}
    return api.tool("commit", body, user=user)


def undo(api, user=OWNER_UID):
    return api.tool("undo_last", {}, user=user)


def bill(api, txn_id=None, user=OWNER_UID):
    return api.tool("show_bill", {} if txn_id is None else {"txn_id": txn_id}, user=user)


def count(api, model):
    with api.db() as session:
        return session.scalar(select(func.count()).select_from(model))


def due(api, customer_id):
    with api.db() as session:
        return session.scalar(select(customer_dues.c.due).where(customer_dues.c.customer_id == customer_id))


def stock(api, product_id):
    with api.db() as session:
        return session.scalar(select(product_stock.c.stock).where(product_stock.c.product_id == product_id))


# ---- undo_last ------------------------------------------------------------------------------------


def test_undo_reverses_the_owners_cash_sale_with_a_reversal_entry(api):
    saved = sale(api, "d-1").json()  # S13: S01 saved, then "Pichhli entry hata do"
    response = undo(api)
    assert response.status_code == 200, response.text
    body = response.json()
    assert (body["txn_id"], body["kind"], body["total"]) == (saved["txn_id"], "sale", "48.00")
    assert body["reversal_txn_id"].startswith("t-") and body["reversal_txn_id"] != saved["txn_id"]
    assert (stock(api, "p-maggi"), stock(api, "p-lays")) == (30, 15)

    with api.db() as session:
        reversal = session.get(Txn, body["reversal_txn_id"])
        assert (reversal.kind, reversal.reverses_txn_id, reversal.entered_by, reversal.total, reversal.payment) == (
            "reversal", saved["txn_id"], OWNER_UID, Decimal("48.00"), "cash",
        )
        moves = session.execute(select(StockMove.product_id, StockMove.delta).where(StockMove.txn_id == reversal.id)).all()
        assert sorted(moves) == [("p-lays", 1), ("p-maggi", 2)]
        assert session.get(Txn, saved["txn_id"]) is not None  # never deleted


def test_undoing_a_credit_sale_puts_the_due_back(api):
    sale(api, "d-1", items=FIXTURE, customer_id="c-meena", payment="credit")
    assert due(api, "c-meena") == Decimal("640.00")
    body = undo(api).json()
    assert (body["kind"], body["total"]) == ("sale", "90.00")
    assert (due(api, "c-meena"), stock(api, "p-parleg"), stock(api, "p-water-1l")) == (Decimal("550.00"), 9, 24)
    with api.db() as session:
        assert session.scalars(select(CreditMove.delta).where(CreditMove.txn_id == body["reversal_txn_id"])).all() == [Decimal("-90.00")]


def test_undoing_a_payment_puts_the_due_back(api):
    api.tool("record_payment", {"draft_id": "d-1", "customer_id": "c-meena", "amount": "200.00"}, user=OWNER_UID)
    body = undo(api).json()
    assert (body["kind"], body["total"], due(api, "c-meena")) == ("payment", "200.00", Decimal("550.00"))


def test_undoing_a_restock_takes_the_stock_back_off(api):
    api.tool("restock", {"draft_id": "d-1", "items": [{"product_id": "p-parleg", "qty": 24}]}, user=OWNER_UID)
    body = undo(api).json()
    assert (body["kind"], body["total"], stock(api, "p-parleg")) == ("restock", "0.00", 9)


def test_undo_again_returns_the_same_undo_and_reverses_nothing_more(api):
    sale(api, "d-1", items=[{"product_id": "p-maggi", "qty": 1}])
    sale(api, "d-2")
    first = undo(api).json()
    again = undo(api).json()  # a retry after a barge-in must not undo the Maggi sale too
    assert again == first
    assert (count(api, Txn), stock(api, "p-maggi")) == (4, 29)


def test_two_undos_at_the_same_moment_write_one_reversal(api, monkeypatch):
    sale(api, "d-1")
    first = undo(api).json()
    real = ledger._reversal_of
    calls = []

    def missed_it_once(*args):  # the second call reads before the first one's reversal is visible
        calls.append(1)
        return None if len(calls) == 1 else real(*args)

    monkeypatch.setattr(ledger, "_reversal_of", missed_it_once)
    again = undo(api).json()
    assert again == first
    assert (count(api, Txn), stock(api, "p-maggi")) == (3, 30)


def test_undo_takes_only_the_callers_own_entry(api):
    mine = sale(api, "d-1", items=[{"product_id": "p-maggi", "qty": 1}], user="uid-ramu").json()
    sale(api, "d-2")  # the owner's, saved after the helper's
    body = undo(api, user="uid-ramu").json()
    assert body["txn_id"] == mine["txn_id"]
    assert (stock(api, "p-maggi"), stock(api, "p-lays")) == (28, 14)  # the owner's sale stands


def test_undo_with_nothing_of_the_callers_today_answers_nothing_to_undo(api):
    sale(api, "d-1")
    response = undo(api, user="uid-ramu")
    assert (response.status_code, response.json()) == (404, {"detail": "nothing_to_undo"})
    assert undo(api).status_code == 200


def test_yesterdays_entry_is_not_undone(api):
    india_midnight = datetime.now(ledger.INDIA).replace(hour=0, minute=0, second=0, microsecond=0)
    with api.db() as session:
        session.add(Txn(id="t-yesterday", shop_id="shop-demo", kind="sale", payment="cash", total=Decimal("14.00"),
                        entered_by=OWNER_UID, at=india_midnight - timedelta(minutes=1)))
        session.commit()
    assert undo(api).json() == {"detail": "nothing_to_undo"}


def test_a_sale_still_waiting_for_the_owner_is_not_undone_and_nor_is_the_one_before(api):
    sale(api, "d-1", items=[{"product_id": "p-maggi", "qty": 1}], user="uid-ramu")
    held = sale(api, "d-2", items=FIXTURE, customer_id="c-meena", payment="credit", user="uid-ramu").json()
    assert held["status"] == "pending"
    response = undo(api, user="uid-ramu")
    assert (response.status_code, response.json()) == (409, {"detail": "approval_pending"})
    assert (count(api, Txn), stock(api, "p-maggi")) == (2, 29)


def test_after_a_rejected_or_expired_sale_there_is_nothing_to_undo(api):
    sale(api, "d-1", items=[{"product_id": "p-maggi", "qty": 1}], user="uid-ramu")
    held = sale(api, "d-2", items=FIXTURE, customer_id="c-meena", payment="credit", user="uid-ramu").json()
    with api.db() as session:
        session.execute(update(Approval).where(Approval.id == held["approval_id"]).values(status="rejected"))
        session.commit()
    assert undo(api, user="uid-ramu").json() == {"detail": "nothing_to_undo"}

    with api.db() as session:  # still marked pending, but its 2 minutes are up: expired in all but name
        session.execute(update(Approval).where(Approval.id == held["approval_id"]).values(
            status="pending", expires_at=datetime.now(timezone.utc) - timedelta(seconds=1)))
        session.commit()
    assert undo(api, user="uid-ramu").json() == {"detail": "nothing_to_undo"}
    assert stock(api, "p-maggi") == 29


def test_an_undone_sale_is_no_longer_a_likely_duplicate(api):
    sale(api, "d-1")
    undo(api)
    body = sale(api, "d-2").json()  # S13: said again after the undo, saves without asking
    assert body["status"] == "saved"


# ---- show_bill -----------------------------------------------------------------------------------


def test_the_bill_is_the_callers_latest_sale_with_the_customers_due_now(api):
    saved = sale(api, "d-1", items=FIXTURE, customer_id="c-meena", payment="credit").json()
    response = bill(api)
    assert response.status_code == 200, response.text
    assert response.json() == {
        "txn_id": saved["txn_id"], "total": "90.00", "payment": "credit", "customer": "Meena didi", "total_due": "640.00",
    }


def test_a_walk_in_bill_has_no_customer_or_due(api):
    sale(api, "d-1")
    body = bill(api).json()
    assert (body["total"], body["payment"], body["customer"], body["total_due"]) == ("48.00", "cash", None, None)


def test_a_bill_by_txn_id_and_its_due_as_it_is_now(api):
    first = sale(api, "d-1", items=FIXTURE, customer_id="c-meena", payment="credit").json()
    sale(api, "d-2")
    api.tool("record_payment", {"draft_id": "d-3", "customer_id": "c-meena", "amount": "100.00"})
    body = bill(api, first["txn_id"]).json()
    assert (body["txn_id"], body["total"], body["total_due"]) == (first["txn_id"], "90.00", "540.00")


def test_the_latest_bill_is_the_callers_own(api):
    mine = sale(api, "d-1", items=[{"product_id": "p-maggi", "qty": 1}], user="uid-ramu").json()
    sale(api, "d-2")
    assert bill(api, user="uid-ramu").json()["txn_id"] == mine["txn_id"]


def test_an_undone_sale_has_no_bill(api):
    first = sale(api, "d-1", items=[{"product_id": "p-maggi", "qty": 1}]).json()
    second = sale(api, "d-2").json()
    undo(api)
    assert bill(api).json()["txn_id"] == first["txn_id"]
    assert bill(api, second["txn_id"]).json() == {"detail": "not_found"}


def test_no_bill_for_nothing_today_a_payment_a_restock_or_an_unknown_id(api):
    assert (bill(api).status_code, bill(api).json()) == (404, {"detail": "not_found"})
    paid = api.tool("record_payment", {"draft_id": "d-1", "customer_id": "c-meena", "amount": "100.00"}).json()
    stocked = api.tool("restock", {"draft_id": "d-2", "items": [{"product_id": "p-maggi", "qty": 1}]}).json()
    for txn_id in (paid["txn_id"], stocked["txn_id"], "t-nothing"):
        assert bill(api, txn_id).json() == {"detail": "not_found"}
    assert bill(api).json() == {"detail": "not_found"}


def test_show_bill_saves_nothing(api):
    sale(api, "d-1")
    before = count(api, Txn)
    bill(api)
    assert count(api, Txn) == before
