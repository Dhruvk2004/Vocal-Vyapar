"""A saved sale's bill (S23, P5, PR 18), on the seeded test database.

Seed numbers used: Sharma Kirana Store; Khan bhai owes 210.00 of 250.00; Sugar 1 kg 50.00, Maggi 14.00,
Lays 20.00. The owner has no name, so entries read "Owner"; Ramu is the helper.
"""
from datetime import timedelta
from decimal import Decimal

from app import ledger
from app.models import Shop, Txn
from tests.conftest import OWNER_UID

SUGAR = [{"product_id": "p-sugar-1kg", "qty": 2}]  # 100.00
S01 = [{"product_id": "p-maggi", "qty": 2}, {"product_id": "p-lays", "qty": 1}]  # 48.00


def sale(api, draft_id, items=SUGAR, customer_id=None, payment="cash", user=OWNER_UID):
    body = {"draft_id": draft_id, "customer_id": customer_id, "items": items, "payment": payment}
    return api.tool("commit", body, user=user).json()


def bill(api, entry_id, token="owner-email"):
    return api.call("GET", f"/entries/{entry_id}/bill", token=token)


def read(api, entry_id, token="owner-email"):
    response = bill(api, entry_id, token)
    assert response.status_code == 200, response.text
    body = response.json()
    assert body.pop("time").endswith("+05:30")
    return body


def not_found(api, entry_id, token="owner-email"):
    response = bill(api, entry_id, token)
    assert (response.status_code, response.json()) == (404, {"detail": "not_found"}), response.text


# ---- what a bill says ---------------------------------------------------------------------------------


def test_a_credit_sale_shows_the_dues_before_and_after(api):
    saved = sale(api, "d-1", customer_id="c-khan", payment="credit")  # S23: Khan bhai 210.00 + 100.00
    assert read(api, saved["txn_id"]) == {
        "entry_id": saved["txn_id"], "shop_name": "Sharma Kirana Store", "customer": "Khan bhai",
        "entered_by": "Owner",
        "items": [{"name": "Sugar 1 kg", "qty": 2, "unit_price": "50.00", "line_total": "100.00"}],
        "total": "100.00", "payment": "credit",
        "previous_due": "210.00", "this_credit": "100.00", "total_due": "310.00",
    }


def test_a_walk_in_cash_sale_has_no_dues(api):
    saved = sale(api, "d-1", items=S01)
    body = read(api, saved["txn_id"])
    assert (body["customer"], body["payment"], body["total"]) == (None, "cash", "48.00")
    assert [i["name"] for i in body["items"]] == ["Maggi", "Lays"]
    assert (body["previous_due"], body["this_credit"], body["total_due"]) == (None, None, None)


def test_a_cash_sale_to_a_customer_shows_their_due_unchanged(api):
    saved = sale(api, "d-1", customer_id="c-khan")
    body = read(api, saved["txn_id"])
    assert (body["customer"], body["previous_due"], body["this_credit"], body["total_due"]) == (
        "Khan bhai", "210.00", None, "210.00",
    )


def test_a_bill_stays_as_it_was_when_saved(api):
    first = sale(api, "d-1", customer_id="c-khan", payment="credit")  # 210.00 -> 310.00
    api.tool("record_payment", {"draft_id": "d-2", "customer_id": "c-khan", "amount": "60.00"}, user=OWNER_UID)
    second = sale(api, "d-3", items=[{"product_id": "p-maggi", "qty": 1}], customer_id="c-khan", payment="credit")
    assert (read(api, first["txn_id"])["previous_due"], read(api, first["txn_id"])["total_due"]) == ("210.00", "310.00")
    later = read(api, second["txn_id"])  # 310.00 - 60.00 = 250.00, + 14.00
    assert (later["previous_due"], later["this_credit"], later["total_due"]) == ("250.00", "14.00", "264.00")


def test_an_approved_sale_has_a_bill_entered_by_the_helper(api):
    held = sale(api, "d-1", items=SUGAR, customer_id="c-khan", payment="credit", user="uid-ramu")  # 310 > 250
    assert held["status"] == "pending"
    not_found(api, held["approval_id"])  # a held sale has no bill yet
    api.call("POST", f"/approvals/{held['approval_id']}/decision", {"decision": "approve"}, "owner-email")
    txn_id = next(e["id"] for e in api.call("GET", "/entries/today", token="owner-email").json()["entries"])
    body = read(api, txn_id)
    assert (body["entered_by"], body["previous_due"], body["total_due"]) == ("Ramu", "210.00", "310.00")


def test_a_bill_from_an_earlier_day_still_opens(api):
    with api.db() as session:
        session.add(Txn(id="t-last-week", shop_id="shop-demo", kind="sale", payment="cash", total=Decimal("14.00"),
                        entered_by=OWNER_UID, at=ledger.india_today_start() - timedelta(days=7)))
        session.commit()
    assert read(api, "t-last-week")["total"] == "14.00"


# ---- who can open it ----------------------------------------------------------------------------------


def test_a_helper_opens_their_own_sales_bill_only(api):
    mine = sale(api, "d-1", items=S01, user="uid-ramu")
    owners = sale(api, "d-2")  # sugar: not a duplicate of Ramu's
    assert read(api, mine["txn_id"], token="ramu")["entered_by"] == "Ramu"
    not_found(api, owners["txn_id"], token="ramu")
    assert read(api, mine["txn_id"])["entered_by"] == "Ramu"  # the owner sees the whole shop's


def test_another_shops_sale_is_not_found(api):
    with api.db() as session:
        session.add(Shop(id="shop-other", name="Other Store", code="ZZZZZZ", default_credit_limit=Decimal("500.00")))
        session.flush()
        session.add(Txn(id="t-other-shop", shop_id="shop-other", kind="sale", payment="cash", total=Decimal("10.00")))
        session.commit()
    not_found(api, "t-other-shop")


# ---- what has no bill ---------------------------------------------------------------------------------


def test_payments_restocks_and_unknown_ids_have_no_bill(api):
    paid = api.tool("record_payment", {"draft_id": "d-1", "customer_id": "c-khan", "amount": "60.00"}, user=OWNER_UID)
    stocked = api.tool("restock", {"draft_id": "d-2", "items": [{"product_id": "p-maggi", "qty": 6}]}, user=OWNER_UID)
    not_found(api, paid.json()["txn_id"])
    not_found(api, stocked.json()["txn_id"])
    not_found(api, "t-nothing")


def test_an_undone_sale_and_its_reversal_have_no_bill(api):
    saved = sale(api, "d-1", items=S01)
    undone = api.tool("undo_last", {}, user=OWNER_UID).json()
    not_found(api, saved["txn_id"])
    not_found(api, undone["reversal_txn_id"])


def test_the_opening_entry_has_no_bill(api):
    with api.db() as session:
        opening = session.query(Txn.id).filter(Txn.kind == "opening").scalar()
    not_found(api, opening)
