"""Devices and the approval loop (contract 4, P4, PR 14), on the seeded test database.

Ramu (helper) holds the fixture sale: Meena didi owes 550.00 of 600.00, 2 Water bottles + 5 Parle-G on credit
is 90.00, so she would owe 640.00, 40.00 over. Parle-G has 9 on record (reorder at 10).
"""
from datetime import datetime, timedelta, timezone
from decimal import Decimal

from sqlalchemy import func, select, update

from app.models import Approval, Device, Txn, TxnLine, User, customer_dues, product_stock
from tests.conftest import OWNER_UID

FIXTURE = [{"product_id": "p-water-1l", "qty": 2}, {"product_id": "p-parleg", "qty": 5}]
WORKER_RAMU = {"X-VV-User": "uid-ramu"}


def hold(api, draft_id="d-1", items=FIXTURE, customer_id="c-meena", payment="credit"):
    body = {"draft_id": draft_id, "customer_id": customer_id, "items": items, "payment": payment}
    answer = api.tool("commit", body, user="uid-ramu").json()
    assert answer["status"] == "pending", answer
    return answer["approval_id"]


def read(api, approval_id, token="owner-email"):
    return api.call("GET", f"/approvals/{approval_id}", token=token)


def poll(api, approval_id, user="uid-ramu"):
    return api.call("GET", f"/approvals/{approval_id}", None, "worker", {"X-VV-User": user})


def decide(api, approval_id, decision="approve", token="owner-email"):
    return api.call("POST", f"/approvals/{approval_id}/decision", {"decision": decision}, token)


def run_out(api, approval_id):
    with api.db() as session:
        session.execute(update(Approval).where(Approval.id == approval_id).values(
            expires_at=datetime.now(timezone.utc) - timedelta(seconds=1)))
        session.commit()


def count(api, model):
    with api.db() as session:
        return session.scalar(select(func.count()).select_from(model))


def due(api, customer_id):
    with api.db() as session:
        return session.scalar(select(customer_dues.c.due).where(customer_dues.c.customer_id == customer_id))


def stock(api, product_id):
    with api.db() as session:
        return session.scalar(select(product_stock.c.stock).where(product_stock.c.product_id == product_id))


# ---- POST /devices ----------------------------------------------------------------------------------


def test_a_phone_registers_its_fcm_token_once(api):
    for _ in range(2):
        response = api.call("POST", "/devices", {"fcm_token": "fcm-phone-1"}, "owner-email")
        assert (response.status_code, response.json()) == (200, {"ok": True})
    with api.db() as session:
        assert session.execute(select(Device.user_id, Device.fcm_token)).all() == [(OWNER_UID, "fcm-phone-1")]


def test_one_account_may_have_several_phones(api):
    api.call("POST", "/devices", {"fcm_token": "fcm-phone-1"}, "owner-email")
    api.call("POST", "/devices", {"fcm_token": "fcm-phone-2"}, "owner-email")
    with api.db() as session:
        assert sorted(session.scalars(select(Device.fcm_token).where(Device.user_id == OWNER_UID))) == ["fcm-phone-1", "fcm-phone-2"]


def test_a_phone_signed_in_to_another_account_moves_its_token(api):
    api.call("POST", "/devices", {"fcm_token": "fcm-shared"}, "owner-email")
    api.call("POST", "/devices", {"fcm_token": "fcm-shared"}, "ramu")
    with api.db() as session:
        assert session.execute(select(Device.user_id, Device.fcm_token)).all() == [("uid-ramu", "fcm-shared")]


# ---- GET /approvals/{id} ----------------------------------------------------------------------------


def test_the_owner_reads_everything_s20_shows(api):
    approval_id = hold(api)
    response = read(api, approval_id)
    assert response.status_code == 200, response.text
    body = response.json()
    held, expires = datetime.fromisoformat(body.pop("held_since")), datetime.fromisoformat(body.pop("expires_at"))
    assert (held.utcoffset(), expires - held) == (timedelta(hours=5, minutes=30), timedelta(minutes=2))
    assert body == {
        "id": approval_id, "draft_id": "d-1", "helper": "Ramu",
        "reason": "credit_over_limit", "reasons": ["credit_over_limit"],
        "customer": "Meena didi",
        "items": [
            {"name": "Water bottle 1 L", "qty": 2, "unit_price": "20.00", "line_total": "40.00"},
            {"name": "Parle-G", "qty": 5, "unit_price": "10.00", "line_total": "50.00"},
        ],
        "total": "90.00", "payment": "credit", "status": "pending",
        "limit": "600.00", "previous_due": "550.00", "this_credit": "90.00", "new_due": "640.00", "over_by": "40.00",
        "saved": None,
    }


def test_a_helper_with_no_name_reads_as_helper(api):
    approval_id = hold(api)
    with api.db() as session:
        session.execute(update(User).where(User.id == "uid-ramu").values(name=None))
        session.commit()
    assert read(api, approval_id).json()["helper"] == "Helper"


def test_the_worker_polls_its_own_helpers_approval(api):
    approval_id = hold(api)
    body = poll(api, approval_id).json()
    assert (body["status"], body["saved"]) == ("pending", None)


def test_nobody_reads_an_approval_that_isnt_theirs(api):
    approval_id = hold(api)
    assert poll(api, approval_id, user=OWNER_UID).json() == {"detail": "not_found"}  # not the owner's own sale
    assert read(api, "a-nothing").json() == {"detail": "not_found"}
    assert poll(api, "a-nothing").json() == {"detail": "not_found"}


def test_a_walk_in_sale_held_for_its_price_has_no_customer_or_due(api):
    approval_id = hold(api, items=[{"product_id": "p-maggi", "qty": 1, "unit_price": "40.00"}], customer_id=None, payment="cash")
    body = read(api, approval_id).json()
    assert (body["reason"], body["customer"], body["payment"], body["total"]) == ("unusual_rate", None, "cash", "40.00")
    assert [body[k] for k in ("limit", "previous_due", "this_credit", "new_due", "over_by")] == [None] * 5


def test_a_customers_cash_sale_shows_the_due_but_no_credit(api):
    approval_id = hold(api, items=[{"product_id": "p-maggi", "qty": 1, "unit_price": "40.00"}], payment="cash")
    body = read(api, approval_id).json()
    assert (body["limit"], body["previous_due"], body["this_credit"], body["new_due"], body["over_by"]) == (
        "600.00", "550.00", None, None, None,
    )


def test_past_two_minutes_a_pending_approval_reads_as_expired(api):
    approval_id = hold(api)
    run_out(api, approval_id)
    assert poll(api, approval_id).json()["status"] == "expired"
    with api.db() as session:
        assert session.get(Approval, approval_id).status == "expired"
    assert count(api, Txn) == 1  # the seed's opening entry only


# ---- POST /approvals/{id}/decision ------------------------------------------------------------------


def test_approve_saves_the_held_sale_for_the_helper(api):
    approval_id = hold(api)
    response = decide(api, approval_id)
    assert (response.status_code, response.json()) == (200, {"status": "approved"})
    assert (due(api, "c-meena"), stock(api, "p-parleg"), stock(api, "p-water-1l")) == (Decimal("640.00"), 4, 22)

    with api.db() as session:
        txn = session.scalar(select(Txn).where(Txn.approval_id == approval_id))
        assert (txn.kind, txn.entered_by, txn.approved_by, txn.draft_id, txn.payment, txn.total) == (
            "sale", "uid-ramu", OWNER_UID, "d-1", "credit", Decimal("90.00"),
        )
        approval = session.get(Approval, approval_id)
        assert (approval.status, approval.decided_by) == ("approved", OWNER_UID)

    body = poll(api, approval_id).json()  # S02: the worker's 2-second poll sees it and sends `saved`
    assert body["status"] == "approved"
    assert body["saved"] == {
        "txn_id": txn.id, "total": "90.00", "payment": "credit", "customer_balance": "640.00",
        "warnings": [{"code": "low_stock", "message": "Parle-G: only 4 left after this sale."}],
    }
    assert (body["previous_due"], body["new_due"]) == ("550.00", "640.00")  # as the owner saw it


def test_the_saved_answer_stays_the_same_after_later_sales(api):
    approval_id = hold(api)
    decide(api, approval_id)
    first = poll(api, approval_id).json()
    api.tool("commit", {"draft_id": "d-2", "customer_id": "c-meena", "items": [{"product_id": "p-parleg", "qty": 1}], "payment": "credit"}, user=OWNER_UID)
    assert poll(api, approval_id).json() == first


def test_approve_keeps_the_held_price(api):
    approval_id = hold(api, items=[{"product_id": "p-maggi", "qty": 2, "unit_price": "40.00"}], customer_id="c-ravi", payment="cash")
    decide(api, approval_id)
    with api.db() as session:
        txn = session.scalar(select(Txn).where(Txn.approval_id == approval_id))
        line = session.scalar(select(TxnLine).where(TxnLine.txn_id == txn.id))
        assert (txn.total, line.unit_price, line.line_total) == (Decimal("80.00"), Decimal("40.00"), Decimal("80.00"))


def test_a_new_customers_approved_sale_makes_them_known(api):
    raju = api.tool("add_customer", {"name": "Raju"}).json()
    approval_id = hold(api, items=[{"product_id": "p-maggi", "qty": 1}], customer_id=raju["id"])
    assert read(api, approval_id).json()["reason"] == "unknown_customer"
    decide(api, approval_id)  # S12
    again = api.tool("commit", {"draft_id": "d-2", "customer_id": raju["id"], "items": [{"product_id": "p-lays", "qty": 1}], "payment": "credit"})
    assert again.json()["status"] == "saved"


def test_after_approval_the_workers_commit_retry_returns_the_saved_sale(api):
    approval_id = hold(api)
    decide(api, approval_id)
    again = api.tool("commit", {"draft_id": "d-1", "customer_id": "c-meena", "items": FIXTURE, "payment": "credit"}).json()
    assert (again["status"], again["total"], again["customer_balance"]) == ("saved", "90.00", "640.00")
    assert count(api, Txn) == 2


def test_the_helper_can_undo_a_sale_the_owner_approved(api):
    approval_id = hold(api)
    decide(api, approval_id)
    assert api.tool("undo_last", {}).json()["total"] == "90.00"
    assert due(api, "c-meena") == Decimal("550.00")


def test_reject_drops_the_sale(api):
    approval_id = hold(api)
    assert decide(api, approval_id, "reject").json() == {"status": "rejected"}
    body = poll(api, approval_id).json()
    assert (body["status"], body["saved"]) == ("rejected", None)
    assert (count(api, Txn), due(api, "c-meena"), stock(api, "p-parleg")) == (1, Decimal("550.00"), 9)


def test_the_second_answer_from_another_owner_phone_is_already_decided(api):
    approval_id = hold(api)
    decide(api, approval_id)
    for second in ("approve", "reject"):
        response = decide(api, approval_id, second)
        assert (response.status_code, response.json()) == (409, {"detail": "already_decided"})
    assert (count(api, Txn), read(api, approval_id).json()["status"]) == (2, "approved")


def test_a_decision_after_two_minutes_answers_expired_and_saves_nothing(api):
    approval_id = hold(api)
    run_out(api, approval_id)
    for decision in ("approve", "approve", "reject"):
        response = decide(api, approval_id, decision)
        assert (response.status_code, response.json()) == (200, {"status": "expired"})
    assert (count(api, Txn), due(api, "c-meena")) == (1, Decimal("550.00"))


def test_deciding_an_unknown_approval_is_not_found(api):
    response = decide(api, "a-nothing")
    assert (response.status_code, response.json()) == (404, {"detail": "not_found"})
