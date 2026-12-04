"""calculate_total and add_customer (P3, PR 9), through the worker's route on the seeded test database."""
import pytest
from sqlalchemy import func, select

from app.models import Customer, CustomerAlias, Shop, Txn
from tests.conftest import OWNER_UID

FIXTURE_SALE = [{"product_id": "p-water-1l", "qty": 2}, {"product_id": "p-parleg", "qty": 5}]


# ---- calculate_total -------------------------------------------------------------------------------


def test_the_fixture_sale_totals_90(api):
    response = api.tool("calculate_total", {"items": FIXTURE_SALE})
    assert response.status_code == 200
    assert response.json() == {
        "items": [
            {"product_id": "p-water-1l", "name": "Water bottle 1 L", "qty": 2, "unit_price": "20.00", "line_total": "40.00"},
            {"product_id": "p-parleg", "name": "Parle-G", "qty": 5, "unit_price": "10.00", "line_total": "50.00"},
        ],
        "total": "90.00",
    }


def test_a_spoken_price_replaces_the_list_price_on_its_line_only(api):
    items = [{"product_id": "p-parleg", "qty": 2, "unit_price": "12.50"}, {"product_id": "p-maggi", "qty": 1}]
    body = api.tool("calculate_total", {"items": items}).json()
    assert [(i["unit_price"], i["line_total"]) for i in body["items"]] == [("12.50", "25.00"), ("14.00", "14.00")]
    assert body["total"] == "39.00"


def test_paise_are_exact(api):
    body = api.tool("calculate_total", {"items": [{"product_id": "p-maggi", "qty": 3, "unit_price": "0.33"}]}).json()
    assert body["items"][0]["line_total"] == body["total"] == "0.99"


def test_a_big_order_stays_exact(api):
    body = api.tool("calculate_total", {"items": [{"product_id": "p-rice-1kg", "qty": 9999, "unit_price": "99999.99"}]}).json()
    assert body["total"] == "999899900.01"


def test_the_same_product_twice_stays_two_lines_in_order(api):
    items = [{"product_id": "p-parleg", "qty": 1}, {"product_id": "p-lays", "qty": 2}, {"product_id": "p-parleg", "qty": 3}]
    body = api.tool("calculate_total", {"items": items}).json()
    assert [(i["product_id"], i["qty"]) for i in body["items"]] == [("p-parleg", 1), ("p-lays", 2), ("p-parleg", 3)]
    assert body["total"] == "80.00"


@pytest.mark.parametrize("product_id", ["p-nothing", "P-PARLEG"])
def test_an_unknown_product_is_404(api, product_id):
    response = api.tool("calculate_total", {"items": [{"product_id": product_id, "qty": 1}]})
    assert (response.status_code, response.json()) == (404, {"detail": "unknown_product"})


def test_another_shops_product_is_unknown(api):
    from app.models import Product

    with api.db.begin() as session:
        session.add(Shop(id="shop-other", name="Other", code="ZZ9ZZ9", default_credit_limit="100.00"))
        session.flush()
        session.add(Product(id="p-other", shop_id="shop-other", name="Other thing", unit_price="5.00", reorder_level=1))
    response = api.tool("calculate_total", {"items": [{"product_id": "p-other", "qty": 1}]})
    assert (response.status_code, response.json()) == (404, {"detail": "unknown_product"})


@pytest.mark.parametrize("qty", [0, -1, 1.5, None])
def test_qty_must_be_a_whole_number_of_at_least_one(api, qty):
    assert api.tool("calculate_total", {"items": [{"product_id": "p-parleg", "qty": qty}]}).status_code == 422


def test_working_out_a_total_saves_nothing(api):
    api.tool("calculate_total", {"items": FIXTURE_SALE})
    with api.db() as session:
        assert session.scalar(select(func.count()).select_from(Txn)) == 1  # only the seed's opening entry


# ---- add_customer ----------------------------------------------------------------------------------


def test_a_new_customer_gets_the_shops_default_limit_and_nothing_due(api):
    response = api.tool("add_customer", {"name": "  Raju   bhai "})
    assert response.status_code == 200
    body = response.json()
    assert body["id"].startswith("c-")
    assert body | {"id": "x"} == {"id": "x", "name": "Raju bhai", "due": "0.00", "credit_limit": "500.00", "is_new": True}
    with api.db() as session:
        customer = session.get(Customer, body["id"])
        assert (customer.shop_id, customer.added_by) == ("shop-demo", "uid-ramu")


def test_the_new_customer_is_found_by_name_at_once(api):
    new_id = api.tool("add_customer", {"name": "Raju bhai"}).json()["id"]
    [match] = api.tool("lookup_customer", {"name": "raju bhai"}).json()["matches"]
    assert (match["id"], match["confident"]) == (new_id, True)


@pytest.mark.parametrize("again", ["Raju bhai", "raju  BHAI"])
def test_adding_the_same_name_again_returns_the_same_customer(api, again):
    first = api.tool("add_customer", {"name": "Raju bhai"}).json()
    second = api.tool("add_customer", {"name": again}).json()
    assert second == first | {"is_new": False}
    with api.db() as session:
        assert session.scalar(select(func.count()).select_from(Customer).where(Customer.name == "Raju bhai")) == 1


def test_a_seed_customers_name_returns_that_customer_with_their_due(api):
    body = api.tool("add_customer", {"name": "Meena didi"}).json()
    assert body == {"id": "c-meena", "name": "Meena didi", "due": "550.00", "credit_limit": "600.00", "is_new": False}


def test_the_owner_can_add_one_too(api):
    body = api.tool("add_customer", {"name": "Gopal"}, user=OWNER_UID).json()
    with api.db() as session:
        assert session.get(Customer, body["id"]).added_by == OWNER_UID


def test_a_name_in_any_script_is_kept_as_said(api):
    body = api.tool("add_customer", {"name": "రాజు"}).json()
    assert (body["name"], body["is_new"]) == ("రాజు", True)
    with api.db() as session:
        assert session.scalar(select(CustomerAlias.alias).where(CustomerAlias.customer_id == body["id"])) == "రాజు"


def test_the_same_name_in_another_shop_is_a_different_customer(api):
    with api.db.begin() as session:
        session.add(Shop(id="shop-other", name="Other", code="ZZ9ZZ9", default_credit_limit="100.00"))
        session.flush()
        session.add(Customer(id="c-other-raju", shop_id="shop-other", name="Raju bhai", credit_limit="100.00"))
        session.flush()
        session.add(CustomerAlias(shop_id="shop-other", customer_id="c-other-raju", alias="Raju bhai", folded="raju bhai", script="name"))
    body = api.tool("add_customer", {"name": "Raju bhai"}).json()
    assert body["id"] != "c-other-raju" and body["is_new"] and body["credit_limit"] == "500.00"


@pytest.mark.parametrize("name", ["", "x" * 81])
def test_a_blank_or_overlong_name_is_refused(api, name):
    assert api.tool("add_customer", {"name": name}).status_code == 422
