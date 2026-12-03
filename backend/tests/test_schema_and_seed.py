"""The ledger tables, the append-only guards and the seed loader, against real Postgres."""
from decimal import Decimal

import pytest
from sqlalchemy import func, select, text
from sqlalchemy.exc import DBAPIError, IntegrityError

from app import db, seed
from app.models import (
    CreditMove,
    Customer,
    CustomerAlias,
    Membership,
    Product,
    ProductAlias,
    StockMove,
    Txn,
    TxnLine,
    User,
)

SEED = seed.read_seed()


def dues(session) -> dict[str, Decimal]:
    return dict(session.execute(text("SELECT customer_id, due FROM customer_dues")).all())


def stock(session) -> dict[str, int]:
    return dict(session.execute(text("SELECT product_id, stock FROM product_stock")).all())


def count(session, model) -> int:
    return session.scalar(select(func.count()).select_from(model))


def test_init_runs_twice(db_url):
    db.init(db_url)
    db.init(db_url)


def test_opening_dues_and_stock_are_the_seed(seeded):
    assert dues(seeded) == {c["id"]: Decimal(c["opening_due"]) for c in SEED["customers"]}
    assert stock(seeded) == {p["id"]: p["opening_stock"] for p in SEED["products"]}
    assert seeded.get(Customer, "c-meena").credit_limit == Decimal("600.00")
    assert seeded.get(Product, "p-parleg").unit_price == Decimal("10.00")


def test_the_owner_is_linked_by_uid_with_no_name(seeded):
    uid = SEED["owner"]["user_id"]
    assert seeded.get(Membership, uid).role == "owner"
    assert seeded.get(User, uid).name is None


def test_every_alias_and_name_is_stored_folded(seeded):
    assert seeded.scalar(select(CustomerAlias.customer_id).where(CustomerAlias.folded == "मीना दीदी")) == "c-meena"
    assert seeded.scalar(select(ProductAlias.product_id).where(ProductAlias.folded == "water bottle 1 l")) == "p-water-1l"
    assert seeded.scalar(select(ProductAlias.product_id).where(ProductAlias.folded == "బియ్యం")) == "p-rice-1kg"


def test_loading_twice_changes_nothing(seeded):
    before = (count(seeded, Txn), count(seeded, CreditMove), count(seeded, StockMove), count(seeded, CustomerAlias))
    assert seed.load(seeded, SEED) is False
    seeded.flush()
    assert (count(seeded, Txn), count(seeded, CreditMove), count(seeded, StockMove), count(seeded, CustomerAlias)) == before


def test_reset_undoes_every_sale_and_keeps_who_joined(seeded):
    seeded.add(User(id="uid-ramu", name="Ramu"))
    seeded.flush()
    seeded.add(Membership(user_id="uid-ramu", shop_id="shop-demo", role="helper"))
    seeded.add(Txn(id="t-1", shop_id="shop-demo", kind="sale", customer_id="c-meena", payment="credit", total=Decimal("90.00")))
    seeded.flush()
    seeded.add_all([
        TxnLine(txn_id="t-1", product_id="p-parleg", name="Parle-G", qty=5, unit_price=Decimal("10.00"), line_total=Decimal("50.00")),
        StockMove(txn_id="t-1", product_id="p-parleg", delta=-5),
        CreditMove(txn_id="t-1", customer_id="c-meena", delta=Decimal("90.00")),
    ])
    seeded.commit()
    assert dues(seeded)["c-meena"] == Decimal("640.00") and stock(seeded)["p-parleg"] == 4

    seed.reset(seeded, SEED)
    seeded.commit()
    assert dues(seeded)["c-meena"] == Decimal("550.00") and stock(seeded)["p-parleg"] == 9
    assert seeded.get(Membership, "uid-ramu").role == "helper"


@pytest.mark.parametrize(
    "sql",
    [
        "UPDATE txns SET total = 1",
        "DELETE FROM txns",
        "UPDATE stock_moves SET delta = 100",
        "DELETE FROM stock_moves",
        "UPDATE credit_moves SET delta = 0",
        "DELETE FROM credit_moves",
    ],
)
def test_the_ledger_is_append_only(seeded, sql):
    with pytest.raises(DBAPIError, match="append_only"):
        seeded.execute(text(sql))


def test_a_sales_lines_are_append_only_too(seeded):
    seeded.add(Txn(id="t-2", shop_id="shop-demo", kind="sale", payment="cash", total=Decimal("14.00")))
    seeded.flush()
    seeded.add(TxnLine(txn_id="t-2", product_id="p-maggi", name="Maggi", qty=1, unit_price=Decimal("14.00"), line_total=Decimal("14.00")))
    seeded.flush()
    with pytest.raises(DBAPIError, match="append_only"):
        seeded.execute(text("DELETE FROM txn_lines"))


def test_a_draft_saves_once(seeded):
    seeded.add(Txn(id="t-3", shop_id="shop-demo", kind="sale", payment="cash", draft_id="d-1"))
    seeded.flush()
    seeded.add(Txn(id="t-4", shop_id="shop-demo", kind="sale", payment="cash", draft_id="d-1"))
    with pytest.raises(IntegrityError, match="draft_saved_once"):
        seeded.flush()


def test_an_entry_is_reversed_at_most_once(seeded):
    seeded.add(Txn(id="t-5", shop_id="shop-demo", kind="sale", payment="cash"))
    seeded.flush()
    seeded.add_all([
        Txn(id="t-6", shop_id="shop-demo", kind="reversal", reverses_txn_id="t-5"),
        Txn(id="t-7", shop_id="shop-demo", kind="reversal", reverses_txn_id="t-5"),
    ])
    with pytest.raises(IntegrityError):
        seeded.flush()


def test_no_alias_points_to_two_customers(seeded):
    seeded.add(CustomerAlias(shop_id="shop-demo", customer_id="c-khan", alias="Meena", folded="meena", script="latin"))
    with pytest.raises(IntegrityError, match="customer_alias_once_per_shop"):
        seeded.flush()


@pytest.mark.parametrize("qty", [0, -1])
def test_quantities_are_whole_and_positive(seeded, qty):
    seeded.add(Txn(id="t-8", shop_id="shop-demo", kind="sale", payment="cash"))
    seeded.flush()
    seeded.add(TxnLine(txn_id="t-8", product_id="p-lays", name="Lays", qty=qty, unit_price=Decimal("20.00"), line_total=Decimal("0.00")))
    with pytest.raises(IntegrityError, match="qty_whole_and_positive"):
        seeded.flush()


def test_one_membership_per_account(seeded):
    seeded.add(Membership(user_id=SEED["owner"]["user_id"], shop_id="shop-demo", role="helper"))
    with pytest.raises(IntegrityError):
        seeded.flush()


def test_money_keeps_two_places(seeded):
    assert all(d.as_tuple().exponent == -2 for d in dues(seeded).values())
