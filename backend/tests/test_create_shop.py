"""A signed-in account creates its own shop and becomes its owner (P6, PR 23), so an evaluator can try the
owner side with their own Google account. The shop starts as a copy of the demo shop's customers, products,
stock and opening dues, with its own ids, so nothing of the demo's or another shop's is touched.

The stranger has no shop; Ramu is the demo's helper; OWNER_UID owns the demo shop.
"""
import re
from decimal import Decimal

import pytest
from sqlalchemy import func, select

from app import seed, shops
from app.models import Customer, CustomerAlias, Membership, Product, ProductAlias, Shop, customer_dues, product_stock
from tests import conftest
from tests.conftest import LATER, OWNER_UID

SEED = seed.read_seed()


def create(api, name="Gupta General Store", token="stranger"):
    return api.call("POST", "/shops", {"name": name}, token)


def created(api, name="Gupta General Store", token="stranger"):
    response = create(api, name, token)
    assert response.status_code == 201, response.text
    return response.json()


def dues(session, shop_id):
    rows = session.execute(
        select(Customer.name, customer_dues.c.due, Customer.credit_limit)
        .join(customer_dues, customer_dues.c.customer_id == Customer.id)
        .where(Customer.shop_id == shop_id)
    ).all()
    return {name: (due, limit) for name, due, limit in rows}


def stock(session, shop_id):
    rows = session.execute(
        select(Product.name, product_stock.c.stock, Product.unit_price, Product.reorder_level)
        .join(product_stock, product_stock.c.product_id == Product.id)
        .where(Product.shop_id == shop_id)
    ).all()
    return {name: (left, price, reorder) for name, left, price, reorder in rows}


def count(session, model, shop_id):
    return session.scalar(select(func.count()).select_from(model).where(model.shop_id == shop_id))


@pytest.fixture
def second_stranger(monkeypatch):
    monkeypatch.setitem(conftest.TOKENS, "stranger-2", {"uid": "uid-stranger-2", "exp": LATER})
    return "stranger-2"


# ---- creating ---------------------------------------------------------------------------------------


def test_creating_a_shop_makes_you_its_owner_with_a_code(api):
    body = created(api, name="  Gupta General Store  ")
    assert set(body) == {"shop_id", "shop_name", "code", "role"}
    assert body["shop_name"] == "Gupta General Store"  # spaces at either end dropped
    assert body["role"] == "owner"
    assert re.fullmatch(r"shop-[0-9a-f]{8}", body["shop_id"])
    assert re.fullmatch(r"[A-Z0-9]{6}", body["code"])
    me = api.call("GET", "/me", token="stranger").json()
    assert (me["role"], me["shop_id"], me["shop_name"], me["shop_code"]) == (
        "owner", body["shop_id"], "Gupta General Store", body["code"],
    )


def test_the_new_shop_starts_as_a_copy_of_the_demo_and_the_demo_is_untouched(api):
    with api.db() as session:
        demo_before = (dues(session, "shop-demo"), stock(session, "shop-demo"),
                       count(session, CustomerAlias, "shop-demo"), count(session, ProductAlias, "shop-demo"))
    shop_id = created(api)["shop_id"]
    with api.db() as session:
        assert dues(session, shop_id) == {
            c["name"]: (Decimal(c["opening_due"]), Decimal(c["credit_limit"])) for c in SEED["customers"]
        }
        assert stock(session, shop_id) == {
            p["name"]: (p["opening_stock"], Decimal(p["unit_price"]), p["reorder_level"]) for p in SEED["products"]
        }
        assert count(session, CustomerAlias, shop_id) == demo_before[2]
        assert count(session, ProductAlias, shop_id) == demo_before[3]
        assert session.get(Shop, shop_id).default_credit_limit == Decimal(SEED["shop"]["default_credit_limit"])
        ids = set(session.scalars(select(Customer.id).where(Customer.shop_id == shop_id)))
        assert ids and not ids & {c["id"] for c in SEED["customers"]}  # its own ids, never the demo's
        assert (dues(session, "shop-demo"), stock(session, "shop-demo"),
                count(session, CustomerAlias, "shop-demo"), count(session, ProductAlias, "shop-demo")) == demo_before


def test_the_new_owner_works_in_their_own_shop_only(api):
    shop_id = created(api)["shop_id"]
    with api.db() as session:
        stranger_meena = session.scalar(select(Customer.id).where(Customer.shop_id == shop_id, Customer.name == "Meena didi"))
        stranger_maggi = session.scalar(select(Product.id).where(Product.shop_id == shop_id, Product.name == "Maggi"))
    found = api.tool("lookup_customer", {"name": "meena"}, user="uid-stranger").json()["matches"]
    assert [m["id"] for m in found] == [stranger_meena]
    sale = {"draft_id": "d-1", "customer_id": stranger_meena, "items": [{"product_id": stranger_maggi, "qty": 1}],
            "payment": "cash"}
    assert api.tool("commit", sale, user="uid-stranger").json()["status"] == "saved"
    with api.db() as session:
        assert stock(session, shop_id)["Maggi"][0] == 29
        assert stock(session, "shop-demo")["Maggi"][0] == 30


def test_two_shops_get_different_codes(api, second_stranger):
    first = created(api)
    second = created(api, name="Second Store", token=second_stranger)
    assert first["code"] != second["code"] and first["shop_id"] != second["shop_id"]


def test_a_code_already_taken_is_never_given_again(api, monkeypatch):
    codes = iter([SEED["shop"]["code"], "ZZ22ZZ"])
    monkeypatch.setattr(shops, "new_code", lambda: next(codes))
    assert created(api)["code"] == "ZZ22ZZ"


def test_a_helper_joins_the_new_shop_with_its_code(api, second_stranger):
    shop = created(api)
    typed = " ".join(shop["code"].lower())  # spaces and case don't matter
    joined = api.call("POST", "/shops/join", {"code": typed}, second_stranger)
    assert (joined.status_code, joined.json()) == (200, {"shop_id": shop["shop_id"], "shop_name": "Gupta General Store", "role": "helper"})
    me = api.call("GET", "/me", token=second_stranger).json()
    assert (me["role"], me["shop_id"], me["shop_code"]) == ("helper", shop["shop_id"], None)


# ---- refused --------------------------------------------------------------------------------------------


def test_creating_a_second_shop_is_409(api):
    created(api)
    again = create(api, name="Another")
    assert (again.status_code, again.json()) == (409, {"detail": "already_member"})


@pytest.mark.parametrize("token", ["ramu", "owner-email"])
def test_a_helper_or_the_demo_owner_cannot_create_a_shop(api, token):
    response = create(api, token=token)
    assert (response.status_code, response.json()) == (409, {"detail": "already_member"})
    with api.db() as session:
        assert session.scalar(select(func.count()).select_from(Shop)) == 1


@pytest.mark.parametrize("name", ["", "   ", "x" * 41])
def test_a_bad_shop_name_is_422(api, name):
    assert create(api, name=name).status_code == 422


def test_creating_needs_sign_in(api):
    assert api.call("POST", "/shops", {"name": "Gupta General Store"}).status_code == 401


def test_a_failure_halfway_leaves_no_shop_behind(api, monkeypatch):
    def broken(*args, **kwargs):
        raise RuntimeError("disk full")

    monkeypatch.setattr(seed, "write_contents", broken)
    with pytest.raises(RuntimeError):
        create(api)
    with api.db() as session:
        assert session.scalar(select(func.count()).select_from(Shop)) == 1
        assert session.get(Membership, "uid-stranger") is None


# ---- the demo's reset leaves created shops alone --------------------------------------------------------


def test_resetting_the_demo_leaves_a_created_shop_as_it_is(api):
    shop_id = created(api)["shop_id"]
    with api.db() as session:
        meena = session.scalar(select(Customer.id).where(Customer.shop_id == shop_id, Customer.name == "Meena didi"))
    api.tool("record_payment", {"draft_id": "d-1", "customer_id": meena, "amount": "50"}, user="uid-stranger")
    api.tool("record_payment", {"draft_id": "d-1", "customer_id": "c-meena", "amount": "100"}, user=OWNER_UID)
    with api.db() as session:
        seed.reset(session, SEED)
        session.commit()
    with api.db() as session:
        assert dues(session, shop_id)["Meena didi"][0] == Decimal("500.00")  # the created shop's payment stays
        assert dues(session, "shop-demo")["Meena didi"][0] == Decimal("550.00")  # the demo is back to the seed
        assert session.get(Membership, "uid-stranger").role == "owner"
