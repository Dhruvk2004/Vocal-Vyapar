"""Today's entries and the owner's summary (S03, S04, S29, gaps 3–5, P5, PR 16), on the seeded test database.

Seed numbers used: dues Meena didi 550.00, Khan bhai 210.00, Sharma ji 150.00, Lakshmi garu 340.00 (1250.00 from
4 customers); Ravi anna and Pappu owe nothing. The owner has no name, so entries read "Owner"; Ramu is the helper.
"""
from datetime import datetime, timedelta, timezone
from decimal import Decimal

from sqlalchemy import update

from app import ledger
from app.models import Approval, Txn
from tests.conftest import OWNER_UID

FIXTURE = [{"product_id": "p-water-1l", "qty": 2}, {"product_id": "p-parleg", "qty": 5}]  # 90.00
S01 = [{"product_id": "p-maggi", "qty": 2}, {"product_id": "p-lays", "qty": 1}]  # 48.00


def sale(api, draft_id, items=S01, customer_id=None, payment="cash", user=OWNER_UID):
    body = {"draft_id": draft_id, "customer_id": customer_id, "items": items, "payment": payment}
    return api.tool("commit", body, user=user).json()


def entries(api, token="owner-email"):
    response = api.call("GET", "/entries/today", token=token)
    assert response.status_code == 200, response.text
    return response.json()["entries"]


def summary(api):
    response = api.call("GET", "/summary/today", token="owner-email")
    assert response.status_code == 200, response.text
    return response.json()


def add_old_sale(api, txn_id, moment, total="14.00"):
    with api.db() as session:
        session.add(Txn(id=txn_id, shop_id="shop-demo", kind="sale", payment="cash", total=Decimal(total),
                        entered_by=OWNER_UID, at=moment))
        session.commit()


def held(api, draft_id="d-h", items=FIXTURE, customer_id="c-meena"):
    answer = sale(api, draft_id, items=items, customer_id=customer_id, payment="credit", user="uid-ramu")
    assert answer["status"] == "pending", answer
    return answer["approval_id"]


def set_approval(api, approval_id, **values):
    with api.db() as session:
        session.execute(update(Approval).where(Approval.id == approval_id).values(**values))
        session.commit()


# ---- GET /entries/today -------------------------------------------------------------------------------


def test_a_fresh_day_has_no_entries(api):
    assert entries(api) == []  # the seed's opening entry is never listed


def test_the_owner_sees_every_kind_of_entry_newest_first(api):
    mine = sale(api, "d-1", items=[{"product_id": "p-maggi", "qty": 1}], customer_id="c-ravi", payment="credit", user="uid-ramu")
    paid = api.tool("record_payment", {"draft_id": "d-2", "customer_id": "c-meena", "amount": "200.00"}, user=OWNER_UID).json()
    stocked = api.tool("restock", {"draft_id": "d-3", "items": [{"product_id": "p-parleg", "qty": 24}]}, user=OWNER_UID).json()
    walk_in = sale(api, "d-4")

    rows = entries(api)
    times = [datetime.fromisoformat(r.pop("time")) for r in rows]
    assert all(t.utcoffset() == timedelta(hours=5, minutes=30) for t in times)
    assert times == sorted(times, reverse=True)
    assert rows == [
        {"id": walk_in["txn_id"], "kind": "sale", "customer": None,
         "items": [{"name": "Maggi", "qty": 2}, {"name": "Lays", "qty": 1}],
         "amount": "48.00", "payment": "cash", "entered_by": "Owner", "status": "saved", "approval_id": None},
        {"id": stocked["txn_id"], "kind": "restock", "customer": None, "items": [{"name": "Parle-G", "qty": 24}],
         "amount": "0.00", "payment": None, "entered_by": "Owner", "status": "saved", "approval_id": None},
        {"id": paid["txn_id"], "kind": "payment", "customer": "Meena didi", "items": [],
         "amount": "200.00", "payment": "cash", "entered_by": "Owner", "status": "saved", "approval_id": None},
        {"id": mine["txn_id"], "kind": "sale", "customer": "Ravi anna", "items": [{"name": "Maggi", "qty": 1}],
         "amount": "14.00", "payment": "credit", "entered_by": "Ramu", "status": "saved", "approval_id": None},
    ]


def test_a_helper_sees_only_their_own_entries(api):
    mine = sale(api, "d-1", items=[{"product_id": "p-maggi", "qty": 1}], user="uid-ramu")
    sale(api, "d-2")
    assert [r["id"] for r in entries(api, token="ramu")] == [mine["txn_id"]]


def test_an_undone_entry_shows_as_undone_and_its_reversal_is_not_listed(api):
    saved = sale(api, "d-1")
    api.tool("undo_last", {}, user=OWNER_UID)
    rows = entries(api)
    assert [(r["id"], r["status"]) for r in rows] == [(saved["txn_id"], "undone")]


def test_held_sales_show_with_their_status(api):
    pending = held(api, "d-1")
    rows = entries(api)
    assert [(r["id"], r["status"], r["approval_id"], r["entered_by"], r["amount"], r["customer"]) for r in rows] == [
        (pending, "pending", pending, "Ramu", "90.00", "Meena didi"),
    ]
    assert rows[0]["items"] == [{"name": "Water bottle 1 L", "qty": 2}, {"name": "Parle-G", "qty": 5}]
    assert entries(api, token="ramu")[0]["status"] == "pending"  # the helper sees their own held sale

    set_approval(api, pending, status="rejected")
    assert [(r["status"], r["approval_id"]) for r in entries(api)] == [("rejected", None)]


def test_a_held_sale_past_its_two_minutes_reads_as_expired(api):
    pending = held(api, "d-1")
    set_approval(api, pending, expires_at=datetime.now(timezone.utc) - timedelta(seconds=1))
    assert [(r["id"], r["status"], r["approval_id"]) for r in entries(api)] == [(pending, "expired", None)]


def test_an_approved_sale_is_listed_once_as_saved(api):
    pending = held(api, "d-1")
    assert api.call("POST", f"/approvals/{pending}/decision", {"decision": "approve"}, "owner-email").json() == {"status": "approved"}
    rows = entries(api)
    assert len(rows) == 1
    assert (rows[0]["status"], rows[0]["entered_by"], rows[0]["approval_id"]) == ("saved", "Ramu", None)
    assert rows[0]["id"].startswith("t-")


def test_today_is_the_india_day(api):
    midnight = ledger.india_today_start()
    add_old_sale(api, "t-before-midnight", midnight - timedelta(minutes=1))  # 23:59 IST yesterday
    add_old_sale(api, "t-at-midnight", midnight)  # 00:00 IST today
    assert [r["id"] for r in entries(api)] == ["t-at-midnight"]


# ---- GET /summary/today -------------------------------------------------------------------------------


def test_a_fresh_day_summary(api):
    assert summary(api) == {
        "sales_today": "0.00", "total_due": "1250.00", "customers_with_dues": 4,
        "cash_in_drawer": "0.00", "credit_given": "0.00", "credit_repaid": "0.00",
    }


def test_the_tiles_count_saved_entries_only(api):
    sale(api, "d-1", items=[{"product_id": "p-sugar-1kg", "qty": 1}])  # 50.00 cash, then undone
    api.tool("undo_last", {}, user=OWNER_UID)
    sale(api, "d-2", items=FIXTURE, customer_id="c-meena", payment="credit")  # 90.00 credit, Meena 640.00
    sale(api, "d-3")  # 48.00 cash
    api.tool("record_payment", {"draft_id": "d-4", "customer_id": "c-khan", "amount": "100.00"}, user=OWNER_UID)  # Khan 110.00
    api.tool("restock", {"draft_id": "d-5", "items": [{"product_id": "p-maggi", "qty": 6}]}, user=OWNER_UID)
    rejected = held(api, "d-6", items=[{"product_id": "p-maggi", "qty": 1}], customer_id="c-meena")  # 654 > 600
    set_approval(api, rejected, status="rejected")
    assert summary(api) == {
        "sales_today": "138.00", "total_due": "1240.00", "customers_with_dues": 4,
        "cash_in_drawer": "148.00", "credit_given": "90.00", "credit_repaid": "100.00",
    }


def test_an_approved_sale_counts_as_credit_given(api):
    pending = held(api, "d-1")
    api.call("POST", f"/approvals/{pending}/decision", {"decision": "approve"}, "owner-email")
    tiles = summary(api)
    assert (tiles["sales_today"], tiles["credit_given"], tiles["total_due"]) == ("90.00", "90.00", "1340.00")


def test_an_advance_is_cash_in_but_not_a_due(api):
    api.tool("record_payment", {"draft_id": "d-1", "customer_id": "c-ravi", "amount": "50.00"}, user=OWNER_UID)
    tiles = summary(api)
    assert (tiles["cash_in_drawer"], tiles["credit_repaid"], tiles["total_due"], tiles["customers_with_dues"]) == (
        "50.00", "50.00", "1250.00", 4,
    )


def test_yesterdays_sales_are_not_today(api):
    add_old_sale(api, "t-yesterday", ledger.india_today_start() - timedelta(minutes=1))
    assert summary(api)["sales_today"] == "0.00"


def test_a_helper_gets_no_summary(api):
    response = api.call("GET", "/summary/today", token="ramu")
    assert (response.status_code, response.json()) == (403, {"detail": "owner_only"})
