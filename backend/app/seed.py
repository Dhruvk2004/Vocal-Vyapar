"""Loads the demo shop from contracts/seed/demo_shop.json (contract 5).

    python -m app.seed load    # only when the shop isn't there yet; running it again changes nothing
    python -m app.seed reset   # back to exactly the seed: before every scenario and every take

Opening dues and stock are written as one `opening` ledger entry, so dues and stock are always sums of
moves. Reset empties the demo shop's ledger, approvals, customers and products, and every join attempt,
then loads the seed again. Accounts, memberships (a helper who joined stays joined), push devices and every
shop someone created (POST /shops) are kept as they are. Reset switches the append-only guards off for its
own transaction only: it is a demo tool, never called by the API.

`write_contents` is also how POST /shops starts a new shop: the seed's customers, products, stock and
opening dues, under that shop's own ids.
"""
import json
import sys
from decimal import Decimal
from pathlib import Path

from sqlalchemy import delete, select, text
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.orm import Session

from app import db
from app.models import (
    Approval,
    CreditMove,
    Customer,
    CustomerAlias,
    JoinAttempt,
    Membership,
    Product,
    ProductAlias,
    Shop,
    StockMove,
    Txn,
    TxnLine,
    User,
)
from app.settings import settings
from app.text import fold

APPEND_ONLY_TABLES = ("txns", "txn_lines", "stock_moves", "credit_moves")  # app/db.py guards these


def read_seed(path: str | Path | None = None) -> dict:
    return json.loads(Path(path or settings.seed_path).read_text(encoding="utf-8"))


def load(session: Session, seed: dict) -> bool:
    """Loads the shop if it isn't there. Returns True when it loaded something."""
    if session.get(Shop, seed["shop"]["id"]) is not None:
        return False
    _write(session, seed)
    return True


def reset(session: Session, seed: dict) -> None:
    """Back to exactly the seed, for the seed's shop only. The guards are off only inside this transaction:
    ALTER TABLE is transactional, so a failure leaves them on and nothing deleted."""
    shop_id = seed["shop"]["id"]
    for table in APPEND_ONLY_TABLES:
        session.execute(text(f"ALTER TABLE {table} DISABLE TRIGGER {table}_append_only"))
    txns = select(Txn.id).where(Txn.shop_id == shop_id)
    for model in (CreditMove, StockMove, TxnLine):
        session.execute(delete(model).where(model.txn_id.in_(txns)))
    session.execute(delete(Txn).where(Txn.shop_id == shop_id))
    for model in (Approval, CustomerAlias, Customer, ProductAlias, Product):
        session.execute(delete(model).where(model.shop_id == shop_id))
    session.execute(delete(JoinAttempt))  # not per shop: a wrong-code lock is lifted for everyone
    for table in APPEND_ONLY_TABLES:
        session.execute(text(f"ALTER TABLE {table} ENABLE TRIGGER {table}_append_only"))
    _write(session, seed)


def _write(session: Session, seed: dict) -> None:
    shop = seed["shop"]
    session.execute(
        insert(Shop)
        .values(
            id=shop["id"],
            name=shop["name"],
            code=shop["code"],
            default_credit_limit=Decimal(shop["default_credit_limit"]),
            timezone=shop["timezone"],
        )
        .on_conflict_do_update(
            index_elements=[Shop.id],
            set_={"name": shop["name"], "code": shop["code"], "default_credit_limit": Decimal(shop["default_credit_limit"])},
        )
    )
    owner = seed["owner"]["user_id"]
    session.execute(insert(User).values(id=owner).on_conflict_do_nothing())
    session.execute(
        insert(Membership)
        .values(user_id=owner, shop_id=shop["id"], role="owner")
        .on_conflict_do_update(index_elements=[Membership.user_id], set_={"shop_id": shop["id"], "role": "owner"})
    )

    write_contents(session, seed, shop_id=shop["id"])


def write_contents(session: Session, seed: dict, *, shop_id: str, id_suffix: str | None = None) -> None:
    """The seed's customers, products and their aliases, and one `opening` entry with the opening dues and
    stock, all in shop `shop_id`. Customer and product ids are global keys, so any shop but the seed's own
    gets them with `-<id_suffix>` added ("c-meena-1a2b3c4d") and never touches the demo's rows."""

    def own(seed_id: str) -> str:
        return seed_id if id_suffix is None else f"{seed_id}-{id_suffix}"

    opening = Txn(id=f"t-opening-{shop_id}", shop_id=shop_id, kind="opening")
    session.add(opening)
    for c in seed["customers"]:
        session.add(Customer(id=own(c["id"]), shop_id=shop_id, name=c["name"], credit_limit=Decimal(c["credit_limit"])))
        session.add_all(
            CustomerAlias(shop_id=shop_id, customer_id=own(c["id"]), alias=alias, folded=key, script=script)
            for key, (alias, script) in _aliases(c).items()
        )
    for p in seed["products"]:
        session.add(
            Product(
                id=own(p["id"]),
                shop_id=shop_id,
                name=p["name"],
                unit_price=Decimal(p["unit_price"]),
                reorder_level=p["reorder_level"],
            )
        )
        session.add_all(
            ProductAlias(shop_id=shop_id, product_id=own(p["id"]), alias=alias, folded=key, script=script)
            for key, (alias, script) in _aliases(p).items()
        )
    session.flush()
    session.add_all(
        CreditMove(txn_id=opening.id, customer_id=own(c["id"]), delta=Decimal(c["opening_due"]))
        for c in seed["customers"]
        if Decimal(c["opening_due"]) != 0
    )
    session.add_all(
        StockMove(txn_id=opening.id, product_id=own(p["id"]), delta=p["opening_stock"])
        for p in seed["products"]
        if p["opening_stock"] != 0
    )
    session.flush()


def _aliases(entry: dict) -> dict[str, tuple[str, str]]:
    """The display name and every alias, one row per folded form (the first spelling wins)."""
    out: dict[str, tuple[str, str]] = {fold(entry["name"]): (entry["name"], "name")}
    for script, aliases in entry["aliases"].items():
        for alias in aliases:
            out.setdefault(fold(alias), (alias, script))
    return out


def main(argv: list[str]) -> None:
    if argv not in (["load"], ["reset"]):
        sys.exit("usage: python -m app.seed load|reset")
    db.init()
    seed = read_seed()
    with db.sessions().begin() as session:
        if argv == ["reset"]:
            reset(session, seed)
            print(f"{seed['shop']['id']}: reset to the seed")
        else:
            print(f"{seed['shop']['id']}: {'loaded' if load(session, seed) else 'already there, nothing changed'}")
        dues = session.execute(select(text("count(*)")).select_from(text("customer_dues"))).scalar_one()
        print(f"{dues} customers, {len(seed['products'])} products")


if __name__ == "__main__":
    main(sys.argv[1:])
