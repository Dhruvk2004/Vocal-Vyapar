"""record_payment and restock (P3, PR 12): saved straight away for either role, on the seeded test database.

Seed numbers used: Meena didi owes 550.00, Khan bhai 210.00, Ravi anna nothing; Parle-G 9 on record
(reorder at 10), Maggi 30, Rice 0.
"""
from decimal import Decimal

from sqlalchemy import func, select

from app import ledger
from app.models import Approval, CreditMove, StockMove, Txn, TxnLine, customer_dues, product_stock
from tests.conftest import OWNER_UID


def pay(api, draft_id, customer_id="c-meena", amount="200.00", user=OWNER_UID):
    return api.tool("record_payment", {"draft_id": draft_id, "customer_id": customer_id, "amount": amount}, user=user)


def restock(api, draft_id, items, user=OWNER_UID):
    return api.tool("restock", {"draft_id": draft_id, "items": items}, user=user)


def sale(api, draft_id, items, customer_id="c-meena", payment="credit", user=OWNER_UID, **extra):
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


# ---- record_payment ---------------------------------------------------------------------------------


def test_a_payment_lowers_the_due_with_one_entry_and_one_credit_move(api):
    response = pay(api, "d-1")  # S15: "Meena didi ne do sau rupaye diye"
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["txn_id"].startswith("t-")
    assert (body["amount"], body["customer_balance"], body["warnings"]) == ("200.00", "350.00", [])

    with api.db() as session:
        txn = session.get(Txn, body["txn_id"])
        assert (txn.kind, txn.customer_id, txn.payment, txn.total, txn.entered_by, txn.draft_id) == (
            "payment", "c-meena", "cash", Decimal("200.00"), OWNER_UID, "d-1",
        )
        assert session.scalars(select(CreditMove.delta).where(CreditMove.txn_id == txn.id)).all() == [Decimal("-200.00")]
        assert session.scalar(select(func.count()).select_from(TxnLine).where(TxnLine.txn_id == txn.id)) == 0
        assert session.scalar(select(func.count()).select_from(StockMove).where(StockMove.txn_id == txn.id)) == 0
    assert due(api, "c-meena") == Decimal("350.00")


def test_a_helper_records_a_payment_and_it_is_never_held(api):
    body = pay(api, "d-1", customer_id="c-khan", amount="10.00", user="uid-ramu").json()
    assert (body["customer_balance"], count(api, Approval)) == ("200.00", 0)
    with api.db() as session:
        assert session.get(Txn, body["txn_id"]).entered_by == "uid-ramu"


def test_paying_exactly_the_due_clears_it_without_a_warning(api):
    body = pay(api, "d-1", customer_id="c-khan", amount="210.00").json()
    assert (body["customer_balance"], body["warnings"]) == ("0.00", [])


def test_paying_more_than_the_due_keeps_the_extra_as_an_advance(api):
    body = pay(api, "d-1", customer_id="c-khan", amount="300.00").json()
    assert body["customer_balance"] == "-90.00"
    assert body["warnings"] == [
        {"code": "advance", "message": "Khan bhai owed ₹210.00; the extra ₹90.00 is kept as an advance."}
    ]
    assert due(api, "c-khan") == Decimal("-90.00")


def test_a_payment_from_someone_who_owes_nothing_is_all_advance(api):
    body = pay(api, "d-1", customer_id="c-ravi", amount="50.00").json()
    assert body["customer_balance"] == "-50.00"
    assert body["warnings"] == [
        {"code": "advance", "message": "Ravi anna owed nothing; the ₹50.00 is kept as an advance."}
    ]


def test_an_advance_is_used_up_by_the_next_credit_sale(api):
    pay(api, "d-1", customer_id="c-ravi", amount="50.00")
    body = sale(api, "d-2", [{"product_id": "p-maggi", "qty": 1}], customer_id="c-ravi").json()
    assert (body["status"], body["customer_balance"]) == ("saved", "-36.00")


def test_the_next_sale_is_checked_against_the_lower_due(api):
    pay(api, "d-1")
    rules = api.tool("check_rules", {"customer_id": "c-meena", "items": [{"product_id": "p-maggi", "qty": 5}], "payment": "credit"}).json()
    assert (rules["due_after"], rules["over_by"], rules["warnings"]) == ("420.00", None, [])


def test_the_same_payment_draft_again_returns_the_first_answer_and_saves_nothing_new(api):
    first = pay(api, "d-1").json()
    again = pay(api, "d-1", amount="999.00").json()
    assert (again["txn_id"], again["amount"], again["customer_balance"]) == (first["txn_id"], "200.00", "350.00")
    assert (count(api, Txn), due(api, "c-meena")) == (2, Decimal("350.00"))


def test_two_payments_of_one_draft_at_the_same_moment_save_it_once(api, monkeypatch):
    first = pay(api, "d-1").json()
    real = ledger._entry_for_draft
    calls = []

    def missed_it_once(*args):  # the second call reads before the first one's row is visible
        calls.append(1)
        return None if len(calls) == 1 else real(*args)

    monkeypatch.setattr(ledger, "_entry_for_draft", missed_it_once)
    again = pay(api, "d-1").json()
    assert again["txn_id"] == first["txn_id"]
    assert due(api, "c-meena") == Decimal("350.00")


def test_a_payment_does_not_make_a_new_customer_known(api):
    raju = api.tool("add_customer", {"name": "Raju"}, user="uid-ramu").json()
    pay(api, "d-1", customer_id=raju["id"], amount="20.00", user="uid-ramu")
    held = sale(api, "d-2", [{"product_id": "p-maggi", "qty": 1}], customer_id=raju["id"], user="uid-ramu").json()
    assert (held["status"], held["reasons"]) == ("pending", ["unknown_customer"])


def test_a_payment_from_an_unknown_customer_saves_nothing(api):
    response = pay(api, "d-1", customer_id="c-nobody")
    assert (response.status_code, response.json()) == (404, {"detail": "unknown_customer"})
    assert count(api, Txn) == 1  # the seed's opening entry


def test_a_zero_payment_is_refused(api):
    response = pay(api, "d-1", amount="0.00")
    assert (response.status_code, response.json()) == (422, {"detail": "amount_not_positive"})
    assert count(api, Txn) == 1


def test_a_negative_amount_or_one_past_the_paise_is_refused_by_the_contract(api):
    assert pay(api, "d-1", amount="-5.00").status_code == 422
    assert pay(api, "d-1", amount="5.005").status_code == 422  # "5" is fine since P6 (tests/test_amounts.py)


# ---- restock ----------------------------------------------------------------------------------------


def test_a_restock_adds_stock_with_one_entry_and_a_move_per_item(api):
    response = restock(api, "d-1", [{"product_id": "p-parleg", "qty": 24}])
    assert response.status_code == 200, response.text
    body = response.json()
    assert body["txn_id"].startswith("t-")
    assert body["items"] == [{"product_id": "p-parleg", "name": "Parle-G", "qty": 24, "stock_left": 33}]

    with api.db() as session:
        txn = session.get(Txn, body["txn_id"])
        assert (txn.kind, txn.customer_id, txn.payment, txn.total, txn.entered_by, txn.draft_id) == (
            "restock", None, None, Decimal("0.00"), OWNER_UID, "d-1",
        )
        lines = session.execute(select(TxnLine.product_id, TxnLine.name, TxnLine.qty).where(TxnLine.txn_id == txn.id)).all()
        assert lines == [("p-parleg", "Parle-G", 24)]
        assert session.execute(select(StockMove.product_id, StockMove.delta).where(StockMove.txn_id == txn.id)).all() == [("p-parleg", 24)]
        assert session.scalar(select(func.count()).select_from(CreditMove).where(CreditMove.txn_id == txn.id)) == 0
    assert stock(api, "p-parleg") == 33


def test_several_items_keep_their_order_and_show_the_stock_after_the_whole_restock(api):
    items = [{"product_id": "p-parleg", "qty": 5}, {"product_id": "p-maggi", "qty": 10}, {"product_id": "p-parleg", "qty": 1}]
    body = restock(api, "d-1", items).json()
    assert [(i["product_id"], i["qty"], i["stock_left"]) for i in body["items"]] == [
        ("p-parleg", 5, 15), ("p-maggi", 10, 40), ("p-parleg", 1, 15),
    ]


def test_a_restock_brings_negative_stock_back_up(api):
    sale(api, "d-1", [{"product_id": "p-rice-1kg", "qty": 1}], payment="cash")  # S14: rice goes to -1
    assert stock(api, "p-rice-1kg") == -1
    assert restock(api, "d-2", [{"product_id": "p-rice-1kg", "qty": 5}]).json()["items"][0]["stock_left"] == 4


def test_a_helper_restocks_and_it_is_never_held(api):
    body = restock(api, "d-1", [{"product_id": "p-maggi", "qty": 6}], user="uid-ramu").json()
    assert (body["items"][0]["stock_left"], count(api, Approval)) == (36, 0)
    with api.db() as session:
        assert session.get(Txn, body["txn_id"]).entered_by == "uid-ramu"


def test_after_a_restock_the_low_stock_warning_is_gone(api):
    items = [{"product_id": "p-parleg", "qty": 5}]
    before = api.tool("check_rules", {"customer_id": None, "items": items, "payment": "cash"}).json()
    assert [w["code"] for w in before["warnings"]] == ["low_stock"]
    restock(api, "d-1", [{"product_id": "p-parleg", "qty": 24}])
    after = api.tool("check_rules", {"customer_id": None, "items": items, "payment": "cash"}).json()
    assert after["warnings"] == []


def test_the_same_restock_draft_again_returns_the_first_answer_and_adds_nothing(api):
    first = restock(api, "d-1", [{"product_id": "p-parleg", "qty": 24}]).json()
    again = restock(api, "d-1", [{"product_id": "p-maggi", "qty": 99}]).json()
    assert again == first
    assert (count(api, Txn), stock(api, "p-parleg"), stock(api, "p-maggi")) == (2, 33, 30)


def test_two_restocks_of_one_draft_at_the_same_moment_add_it_once(api, monkeypatch):
    first = restock(api, "d-1", [{"product_id": "p-parleg", "qty": 24}]).json()
    real = ledger._entry_for_draft
    calls = []

    def missed_it_once(*args):
        calls.append(1)
        return None if len(calls) == 1 else real(*args)

    monkeypatch.setattr(ledger, "_entry_for_draft", missed_it_once)
    again = restock(api, "d-1", [{"product_id": "p-parleg", "qty": 24}]).json()
    assert again["txn_id"] == first["txn_id"]
    assert stock(api, "p-parleg") == 33


def test_a_restock_with_an_unknown_product_adds_nothing(api):
    response = restock(api, "d-1", [{"product_id": "p-parleg", "qty": 5}, {"product_id": "p-nothing", "qty": 1}])
    assert (response.status_code, response.json()) == (404, {"detail": "unknown_product"})
    assert (count(api, Txn), stock(api, "p-parleg")) == (1, 9)


def test_a_restock_of_zero_is_refused_by_the_contract(api):
    assert restock(api, "d-1", [{"product_id": "p-parleg", "qty": 0}]).status_code == 422
    assert restock(api, "d-1", []).status_code == 422


# ---- one draft_id, one kind of entry ----------------------------------------------------------------


def test_a_draft_id_already_used_for_a_sale_cannot_become_a_payment_or_restock(api):
    sale(api, "d-1", [{"product_id": "p-maggi", "qty": 1}], payment="cash")
    assert pay(api, "d-1").json() == {"detail": "draft_id_used"}
    assert restock(api, "d-1", [{"product_id": "p-maggi", "qty": 1}]).json() == {"detail": "draft_id_used"}
    assert count(api, Txn) == 2


def test_a_draft_id_held_for_the_owner_cannot_become_a_payment(api):
    held = sale(api, "d-1", [{"product_id": "p-water-1l", "qty": 3}], user="uid-ramu").json()  # 610.00 of 600.00
    assert held["status"] == "pending"
    response = pay(api, "d-1", user="uid-ramu")
    assert (response.status_code, response.json()) == (409, {"detail": "draft_id_used"})


def test_a_payments_draft_id_cannot_be_committed_as_a_sale(api):
    pay(api, "d-1")
    response = sale(api, "d-1", [{"product_id": "p-maggi", "qty": 1}], payment="cash")
    assert (response.status_code, response.json()) == (409, {"detail": "draft_id_used"})
    assert restock(api, "d-1", [{"product_id": "p-maggi", "qty": 1}]).json() == {"detail": "draft_id_used"}
