"""lookup_customer and lookup_product (P3, PR 8), on the seeded test database through the worker's route.

Every alias in the seed, in every script, must find its own customer or product (AGENTS.md C done-when).
"""
import pytest

from app import seed
from app.lookup import SHOW, best_matches, spoken_key
from app.models import Customer, CustomerAlias, Shop
from app.text import fold

SEED = seed.read_seed()


def tool(api, name, body, user="uid-ramu"):
    return api.call("POST", f"/tools/{name}", body, "worker", {"X-VV-User": user})


def _spoken(entries):
    for entry in entries:
        yield entry["id"], entry["name"]
        for aliases in entry["aliases"].values():
            for alias in aliases:
                yield entry["id"], alias


@pytest.mark.parametrize("customer_id,spoken", list(_spoken(SEED["customers"])))
def test_every_customer_alias_finds_its_customer(api, customer_id, spoken):
    matches = tool(api, "lookup_customer", {"name": spoken}).json()["matches"]
    assert matches[0]["id"] == customer_id and matches[0]["confident"], matches


@pytest.mark.parametrize("product_id,spoken", list(_spoken(SEED["products"])))
def test_every_product_alias_finds_its_product(api, product_id, spoken):
    [result] = tool(api, "lookup_product", {"names": [spoken]}).json()["results"]
    assert result["matches"][0]["product_id"] == product_id and result["matches"][0]["confident"], result


def test_a_customer_comes_with_due_and_limit_as_money(api):
    assert tool(api, "lookup_customer", {"name": "Meena didi"}).json() == {
        "matches": [{"id": "c-meena", "name": "Meena didi", "due": "550.00", "credit_limit": "600.00", "confident": True}]
    }


def test_products_come_with_list_price_and_stock_left_in_the_order_asked(api):
    results = tool(api, "lookup_product", {"names": ["rice", "Parle-G", "something nobody sells"]}).json()["results"]
    assert [r["query"] for r in results] == ["rice", "Parle-G", "something nobody sells"]
    assert results[0]["matches"] == [
        {"product_id": "p-rice-1kg", "name": "Rice 1 kg", "unit_price": "60.00", "stock_left": 0, "confident": True}
    ]
    assert results[1]["matches"][0] | {"stock_left": 9} == {
        "product_id": "p-parleg", "name": "Parle-G", "unit_price": "10.00", "stock_left": 9, "confident": True,
    }
    assert results[2]["matches"] == []


@pytest.mark.parametrize(
    "spoken,customer_id",
    [
        ("meena dide", "c-meena"),  # a slip
        ("Meena didi ko", "c-meena"),  # a Hindi case ending
        ("KHAN BHAIYYA", "c-khan"),
        ("मीना दीदि", "c-meena"),  # short i for long i
        ("laxmi amma", "c-lakshmi"),
    ],
)
def test_a_slip_or_an_extra_word_still_finds_one_clear_customer(api, spoken, customer_id):
    [first, *_] = tool(api, "lookup_customer", {"name": spoken}).json()["matches"]
    assert (first["id"], first["confident"]) == (customer_id, True)


@pytest.mark.parametrize("spoken,product_id", [("parly g", "p-parleg"), ("paani bottle do", "p-water-1l"), ("tata namak", "p-salt-1kg")])
def test_a_slip_still_finds_the_product(api, spoken, product_id):
    [result] = tool(api, "lookup_product", {"names": [spoken]}).json()["results"]
    assert (result["matches"][0]["product_id"], result["matches"][0]["confident"]) == (product_id, True)


def test_a_far_off_name_comes_back_unsure_so_the_agent_asks(api):
    [result] = tool(api, "lookup_product", {"names": ["biskut"]}).json()["results"]
    assert result["matches"][0]["product_id"] == "p-parleg"
    assert not result["matches"][0]["confident"]


def _add_customer(api, cid, name, shop_id="shop-demo"):
    with api.db.begin() as session:
        session.add(Customer(id=cid, shop_id=shop_id, name=name, credit_limit="500.00"))
        session.flush()
        session.add(CustomerAlias(shop_id=shop_id, customer_id=cid, alias=name, folded=fold(name), script="name"))


def test_two_close_names_are_both_offered_and_neither_is_confident(api):
    _add_customer(api, "c-meena-k", "Meena kumari")
    matches = tool(api, "lookup_customer", {"name": "meena ji"}).json()["matches"]
    assert {m["id"] for m in matches[:2]} == {"c-meena", "c-meena-k"}
    assert not any(m["confident"] for m in matches)
    # The exact alias still wins alone.
    assert [m["id"] for m in tool(api, "lookup_customer", {"name": "Meena didi"}).json()["matches"]] == ["c-meena"]


@pytest.mark.parametrize("spoken", ["lakshmi garu ko", "sharma garu ji", "శర్మ గారు కి", "Meena akka ko"])
def test_polite_words_shared_by_several_customers_do_not_make_them_alike(api, spoken):
    [first, *_] = tool(api, "lookup_customer", {"name": spoken}).json()["matches"]
    assert first["confident"], spoken


def test_nobody_close_is_an_empty_list(api):
    assert tool(api, "lookup_customer", {"name": "Zubin"}).json() == {"matches": []}


def test_another_shops_customers_are_never_found(api):
    with api.db.begin() as session:
        session.add(Shop(id="shop-other", name="Other", code="ZZ9ZZ9", default_credit_limit="100.00"))
    _add_customer(api, "c-zubin", "Zubin", shop_id="shop-other")
    assert tool(api, "lookup_customer", {"name": "Zubin"}).json() == {"matches": []}


def test_at_most_three_matches(api):
    for i in range(4):
        _add_customer(api, f"c-ravi-{i}", f"Ravi {i}{i}")
    assert len(tool(api, "lookup_customer", {"name": "ravi"}).json()["matches"]) <= 3


def test_too_many_names_or_an_empty_one_is_refused(api):
    assert tool(api, "lookup_product", {"names": ["a"] * 11}).status_code == 422
    assert tool(api, "lookup_customer", {"name": ""}).status_code == 422


# ---- the matcher alone -----------------------------------------------------------------------------


def test_punctuation_is_a_space_but_vowel_signs_stay():
    assert spoken_key("Parle-G") == spoken_key("parle g") == "parle g"
    assert spoken_key("मीना दीदी") == "मीना दीदी"
    assert spoken_key("லட்சுமி!") == "லட்சுமி"


def test_only_punctuation_matches_nothing():
    assert best_matches("?!", [("c-1", "meena")]) == []


def test_below_the_show_line_nothing_comes_back():
    assert all(h.score >= SHOW for h in best_matches("ram", [("c-ravi", "ravi"), ("c-x", "rama")]))
    assert best_matches("ram", [("c-ravi", "ravi")]) == []
