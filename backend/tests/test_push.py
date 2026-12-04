"""The owner's push when a helper's sale is held (contract 4, R12, P4, PR 15). FCM itself is faked:
`push._send` is replaced, so nothing leaves the machine.

Ramu (helper) holds the fixture sale: Meena didi owes 550.00 of 600.00; 90.00 more on credit is 40.00 over.
"""
from datetime import timedelta

import pytest
from sqlalchemy import select, update

from app import push
from app.models import Approval, Device, User
from tests.conftest import OWNER_UID

FIXTURE = [{"product_id": "p-water-1l", "qty": 2}, {"product_id": "p-parleg", "qty": 5}]


@pytest.fixture
def sent(monkeypatch):
    """Every push the API tried to send; `sent.dead` are tokens the fake FCM rejects, `sent.fail` makes it raise."""
    class Calls(list):
        dead: list
        fail: Exception | None

    calls = Calls()
    calls.dead, calls.fail = [], None

    def fake_send(p):
        if calls.fail is not None:
            raise calls.fail
        calls.append(p)
        return [t for t in p.tokens if t in calls.dead]

    monkeypatch.setattr(push, "_send", fake_send)
    return calls


def phone(api, token, who="owner-email"):
    assert api.call("POST", "/devices", {"fcm_token": token}, who).status_code == 200


def commit(api, draft_id="d-1", items=FIXTURE, customer_id="c-meena", payment="credit", user="uid-ramu"):
    body = {"draft_id": draft_id, "customer_id": customer_id, "items": items, "payment": payment}
    return api.tool("commit", body, user=user).json()


def tokens(api):
    with api.db() as session:
        return sorted(session.scalars(select(Device.fcm_token)))


# ---- who gets it, and what it says -------------------------------------------------------------------


def test_a_held_sale_pushes_every_owner_phone(api, sent):
    phone(api, "owner-phone-1")
    phone(api, "owner-phone-2")  # R12: the owner signed in on two phones
    held = commit(api)
    assert held["status"] == "pending"
    assert len(sent) == 1
    p = sent[0]
    assert (p.approval_id, sorted(p.tokens)) == (held["approval_id"], ["owner-phone-1", "owner-phone-2"])
    assert p.data == {"type": "approval", "approval_id": held["approval_id"]}
    assert (p.title, p.body) == ("Ramu needs your OK", "₹90.00 credit to Meena didi, ₹40.00 over the limit.")


def test_the_helpers_own_phone_is_not_pushed(api, sent):
    phone(api, "owner-phone")
    phone(api, "ramu-phone", who="ramu")
    commit(api)
    assert sent[0].tokens == ["owner-phone"]


def test_a_helper_with_no_name_reads_as_helper(api, sent):
    with api.db() as session:
        session.execute(update(User).where(User.id == "uid-ramu").values(name=None))
        session.commit()
    phone(api, "owner-phone")
    commit(api)
    assert sent[0].title == "Helper needs your OK"


def test_an_unusual_rate_says_the_price_and_the_list_price(api, sent):
    phone(api, "owner-phone")
    commit(api, items=[{"product_id": "p-maggi", "qty": 2, "unit_price": "40.00"}], customer_id="c-ravi", payment="cash")
    assert sent[0].body == "Maggi at ₹40.00 (list price ₹14.00): ₹80.00 cash from Ravi anna."


def test_an_unusual_rate_for_a_walk_in(api, sent):
    phone(api, "owner-phone")
    commit(api, items=[{"product_id": "p-maggi", "qty": 1, "unit_price": "5.00"}], customer_id=None, payment="cash")
    assert sent[0].body == "Maggi at ₹5.00 (list price ₹14.00): ₹5.00 cash from a walk-in customer."


def test_a_new_customer_says_so(api, sent):
    phone(api, "owner-phone")
    raju = api.tool("add_customer", {"name": "Raju"}).json()
    commit(api, items=[{"product_id": "p-maggi", "qty": 1}], customer_id=raju["id"])
    assert sent[0].body == "₹14.00 credit to Raju, a new customer."


def test_the_push_lasts_as_long_as_the_approval(api):
    p = push.Push(approval_id="a-1", tokens=["t-1", "t-2"], data={"type": "approval", "approval_id": "a-1"},
                  title="Ramu needs your OK", body="₹90.00 credit to Meena didi, ₹40.00 over the limit.")
    m = push.message(p)
    assert (m.tokens, m.data, m.notification.title, m.notification.body) == (p.tokens, p.data, p.title, p.body)
    assert (m.android.priority, m.android.ttl) == ("high", timedelta(minutes=2))  # R10: no push after it expires


# ---- when nothing is sent ---------------------------------------------------------------------------


def test_no_owner_phone_no_push_and_the_sale_is_still_held(api, sent):
    held = commit(api)
    assert (held["status"], len(sent)) == ("pending", 0)


def test_the_same_draft_again_does_not_push_twice(api, sent):
    phone(api, "owner-phone")
    first = commit(api)
    again = commit(api)
    assert again == first
    assert len(sent) == 1


def test_sales_that_save_straight_away_push_nobody(api, sent):
    phone(api, "owner-phone")
    assert commit(api, user=OWNER_UID)["status"] == "saved"  # the owner's own over-limit sale: a warning only
    assert commit(api, "d-2", items=[{"product_id": "p-maggi", "qty": 1}], customer_id="c-ravi")["status"] == "saved"
    assert sent == []


# ---- when FCM fails ---------------------------------------------------------------------------------


def test_a_failed_push_never_fails_the_commit(api, sent):
    phone(api, "owner-phone")
    sent.fail = RuntimeError("FCM down")
    held = commit(api)
    assert held["status"] == "pending"
    with api.db() as session:
        assert session.get(Approval, held["approval_id"]).status == "pending"
    assert tokens(api) == ["owner-phone"]  # nothing dropped on an outage


def test_tokens_fcm_rejects_are_deleted_and_the_rest_kept(api, sent):
    phone(api, "owner-old-phone")
    phone(api, "owner-phone")
    sent.dead = ["owner-old-phone"]
    commit(api)
    assert tokens(api) == ["owner-phone"]
