"""The owner's credit list (S26) and stock list (S27) (P5, PR 17), on the seeded test database.

Seed numbers used: dues Meena didi 550.00 of 600.00, Lakshmi garu 340.00 of 1000.00, Khan bhai 210.00 of 250.00,
Sharma ji 150.00 of 1000.00; Ravi anna and Pappu owe nothing. Stock: Parle-G 9 (reorder 10), Rice 0 (5), Maggi 30
(10), Water 24 (6), Amul butter 8 (4), Lays 15 (5), Sugar 20 (5), Tata salt 12 (4).
"""
from datetime import timedelta
from decimal import Decimal

from app import ledger
from app.models import Txn
from tests.conftest import OWNER_UID

FIXTURE = [{"product_id": "p-water-1l", "qty": 2}, {"product_id": "p-parleg", "qty": 5}]  # 90.00


def credit(api):
    response = api.call("GET", "/credit", token="owner-email")
    assert response.status_code == 200, response.text
    return response.json()


def stock(api):
    response = api.call("GET", "/stock", token="owner-email")
    assert response.status_code == 200, response.text
    return response.json()["products"]


def pay(api, draft_id, customer_id, amount):
    body = {"draft_id": draft_id, "customer_id": customer_id, "amount": amount}
    assert api.tool("record_payment", body, user=OWNER_UID).status_code == 200


def sale(api, draft_id, items, customer_id=None, payment="cash"):
    body = {"draft_id": draft_id, "customer_id": customer_id, "items": items, "payment": payment}
    return api.tool("commit", body, user=OWNER_UID).json()


def row(customer_id, name, due, limit, over_by=None, received_today=None):
    return {"id": customer_id, "name": name, "due": due, "limit": limit, "over_by": over_by, "received_today": received_today}


# ---- GET /credit --------------------------------------------------------------------------------------


def test_the_seeds_credit_list_largest_due_first(api):
    assert credit(api) == {
        "total_due": "1250.00", "customers_with_dues": 4, "over_limit": 0,
        "customers": [
            row("c-meena", "Meena didi", "550.00", "600.00"),
            row("c-lakshmi", "Lakshmi garu", "340.00", "1000.00"),
            row("c-khan", "Khan bhai", "210.00", "250.00"),
            row("c-sharma", "Sharma ji", "150.00", "1000.00"),
        ],
    }


def test_a_customer_over_the_limit_shows_by_how_much(api):
    sale(api, "d-1", FIXTURE, customer_id="c-meena", payment="credit")  # the owner's own: saved, 640.00
    body = credit(api)
    assert (body["total_due"], body["over_limit"]) == ("1340.00", 1)
    assert body["customers"][0] == row("c-meena", "Meena didi", "640.00", "600.00", over_by="40.00")


def test_payments_today_show_as_received_today(api):
    pay(api, "d-1", "c-meena", "200.00")  # S15: Meena didi 350.00, 200.00 received today
    pay(api, "d-2", "c-khan", "60.00")
    pay(api, "d-3", "c-khan", "40.00")
    customers = {c["id"]: c for c in credit(api)["customers"]}
    assert (customers["c-meena"]["due"], customers["c-meena"]["received_today"]) == ("350.00", "200.00")
    assert (customers["c-khan"]["due"], customers["c-khan"]["received_today"]) == ("110.00", "100.00")
    assert customers["c-sharma"]["received_today"] is None


def test_an_undone_payment_is_not_received(api):
    pay(api, "d-1", "c-khan", "50.00")
    api.tool("undo_last", {}, user=OWNER_UID)
    khan = next(c for c in credit(api)["customers"] if c["id"] == "c-khan")
    assert (khan["due"], khan["received_today"]) == ("210.00", None)


def test_yesterdays_payment_is_not_received_today(api):
    with api.db() as session:
        session.add(Txn(id="t-old-payment", shop_id="shop-demo", kind="payment", customer_id="c-khan", payment="cash",
                        total=Decimal("20.00"), entered_by=OWNER_UID, at=ledger.india_today_start() - timedelta(minutes=1)))
        session.commit()
    khan = next(c for c in credit(api)["customers"] if c["id"] == "c-khan")
    assert khan["received_today"] is None


def test_someone_who_paid_it_all_or_paid_ahead_owes_nothing_and_is_not_listed(api):
    pay(api, "d-1", "c-sharma", "150.00")
    pay(api, "d-2", "c-ravi", "50.00")  # an advance
    body = credit(api)
    assert [c["id"] for c in body["customers"]] == ["c-meena", "c-lakshmi", "c-khan"]
    assert (body["total_due"], body["customers_with_dues"]) == ("1100.00", 3)


def test_a_helper_cannot_see_the_credit_list(api):
    response = api.call("GET", "/credit", token="ramu")
    assert (response.status_code, response.json()) == (403, {"detail": "owner_only"})


# ---- GET /stock ---------------------------------------------------------------------------------------


def test_the_seeds_stock_list_by_name(api):
    assert stock(api) == [
        {"id": "p-amul-butter", "name": "Amul butter 100 g", "left": 8, "reorder_level": 4, "status": "ok"},
        {"id": "p-lays", "name": "Lays", "left": 15, "reorder_level": 5, "status": "ok"},
        {"id": "p-maggi", "name": "Maggi", "left": 30, "reorder_level": 10, "status": "ok"},
        {"id": "p-parleg", "name": "Parle-G", "left": 9, "reorder_level": 10, "status": "low"},
        {"id": "p-rice-1kg", "name": "Rice 1 kg", "left": 0, "reorder_level": 5, "status": "out"},
        {"id": "p-sugar-1kg", "name": "Sugar 1 kg", "left": 20, "reorder_level": 5, "status": "ok"},
        {"id": "p-salt-1kg", "name": "Tata salt 1 kg", "left": 12, "reorder_level": 4, "status": "ok"},
        {"id": "p-water-1l", "name": "Water bottle 1 L", "left": 24, "reorder_level": 6, "status": "ok"},
    ]


def test_stock_follows_sales_restocks_and_undo(api):
    sale(api, "d-1", [{"product_id": "p-rice-1kg", "qty": 1}])  # S14: sold anyway, -1 on record
    sale(api, "d-2", [{"product_id": "p-maggi", "qty": 20}])  # exactly the reorder level: low
    api.tool("restock", {"draft_id": "d-3", "items": [{"product_id": "p-parleg", "qty": 24}]}, user=OWNER_UID)
    sale(api, "d-4", [{"product_id": "p-lays", "qty": 15}])
    api.tool("undo_last", {}, user=OWNER_UID)  # the Lays sale is undone: 15 again
    left = {p["id"]: (p["left"], p["status"]) for p in stock(api)}
    assert (left["p-rice-1kg"], left["p-maggi"], left["p-parleg"], left["p-lays"]) == (
        (-1, "out"), (10, "low"), (33, "ok"), (15, "ok"),
    )


def test_a_helper_cannot_see_the_stock_list(api):
    response = api.call("GET", "/stock", token="ramu")
    assert (response.status_code, response.json()) == (403, {"detail": "owner_only"})
