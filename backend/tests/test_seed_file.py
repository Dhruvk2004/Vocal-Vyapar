"""contracts/seed/demo_shop.json is contract 5. These checks keep it loadable and keep the demo story true."""
import json
import re
import unicodedata
from decimal import Decimal
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
SEED = json.loads((REPO / "contracts/seed/demo_shop.json").read_text(encoding="utf-8"))
FIXTURE = REPO / "contracts/fixtures/agent-events.sample.jsonl"
MONEY = re.compile(r"^\d+\.\d{2}$")
SCRIPTS = {
    "latin": re.compile(r"^[a-z0-9 '\-]+$"),
    "hi": re.compile(r"^[ऀ-ॿ ]+$"),
    "ta": re.compile(r"^[஀-௿ ]+$"),
    "te": re.compile(r"^[ఀ-౿ ]+$"),
}
CUSTOMERS = {c["id"]: c for c in SEED["customers"]}
PRODUCTS = {p["id"]: p for p in SEED["products"]}


def fold(text: str) -> str:
    """The comparison the lookups use: NFKC, case folded, spaces folded."""
    return " ".join(unicodedata.normalize("NFKC", text).casefold().split())


def test_shop_and_owner():
    shop = SEED["shop"]
    assert SEED["version"] == 1
    assert re.fullmatch(r"[A-Z0-9]{6}", shop["code"])
    assert MONEY.match(shop["default_credit_limit"])
    assert shop["timezone"] == "Asia/Kolkata"
    # Only the uid (R21). Names come from the person at first sign-in, never from the seed.
    assert set(SEED["owner"]) == {"user_id"} and SEED["owner"]["user_id"]


def test_ids_are_unique():
    assert len(CUSTOMERS) == len(SEED["customers"])
    assert len(PRODUCTS) == len(SEED["products"])


def test_every_id_the_fixture_uses_is_in_the_seed():
    customers, products = set(), set()
    for line in FIXTURE.read_text(encoding="utf-8").splitlines():
        event = json.loads(line)
        if event["type"] == "draft" and event["data"]:
            if event["data"]["customer"]:
                customers.add(event["data"]["customer"]["id"])
            products |= {item["product_id"] for item in event["data"]["items"] if item["product_id"]}
    assert customers and products
    assert customers <= CUSTOMERS.keys()
    assert products <= PRODUCTS.keys()


@pytest.mark.parametrize("customer", SEED["customers"], ids=lambda c: c["id"])
def test_customer_numbers(customer):
    assert MONEY.match(customer["opening_due"]) and MONEY.match(customer["credit_limit"])


@pytest.mark.parametrize("product", SEED["products"], ids=lambda p: p["id"])
def test_product_numbers(product):
    assert MONEY.match(product["unit_price"]) and Decimal(product["unit_price"]) > 0
    assert isinstance(product["opening_stock"], int) and product["opening_stock"] >= 0
    assert isinstance(product["reorder_level"], int) and product["reorder_level"] >= 0


@pytest.mark.parametrize("entry", SEED["customers"] + SEED["products"], ids=lambda e: e["id"])
def test_aliases_in_all_four_scripts(entry):
    assert set(entry["aliases"]) == set(SCRIPTS)
    for script, aliases in entry["aliases"].items():
        assert aliases, f"{entry['id']} has no {script} alias"
        for alias in aliases:
            assert SCRIPTS[script].match(alias), f"{entry['id']}: {alias!r} is not {script}"


@pytest.mark.parametrize("entries", [SEED["customers"], SEED["products"]], ids=["customers", "products"])
def test_no_alias_points_to_two_entries(entries):
    owner: dict[str, str] = {}
    for entry in entries:
        for alias in [entry["name"], *(a for group in entry["aliases"].values() for a in group)]:
            key = fold(alias)
            assert owner.setdefault(key, entry["id"]) == entry["id"], f"{alias!r}: {owner[key]} and {entry['id']}"


def test_the_demo_story_holds():
    meena, khan = CUSTOMERS["c-meena"], CUSTOMERS["c-khan"]
    parle, water, rice = PRODUCTS["p-parleg"], PRODUCTS["p-water-1l"], PRODUCTS["p-rice-1kg"]
    fixture_sale = 2 * Decimal(water["unit_price"]) + 5 * Decimal(parle["unit_price"])
    assert fixture_sale == Decimal("90.00")
    # The fixture's credit sale goes over Meena didi's limit, so a helper's is held (contract 4).
    assert Decimal(meena["opening_due"]) + fixture_sale - Decimal(meena["credit_limit"]) == Decimal("40.00")
    # The app's approval sample: Khan bhai 210.00 of 250.00.
    assert (khan["opening_due"], khan["credit_limit"]) == ("210.00", "250.00")
    # 5 Parle-G leave 4, under the reorder level: the low-stock warning.
    assert parle["opening_stock"] - 5 == 4 < parle["reorder_level"]
    assert rice["opening_stock"] == 0
