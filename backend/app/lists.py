"""The owner's credit list (S26) and stock list (S27). Owner: Khushbu.

Credit: everyone who owes something now, largest due first (the app re-sorts it the same way).
- `over_by` only when the due is over the limit; `over_limit` counts them.
- `received_today` is what they paid since midnight India time (gap 4), leaving out undone payments; only
  when above zero.
- `total_due` and `customers_with_dues` are the same numbers as the Today tiles: an advance (a due below
  zero) is not a due, and that customer is not listed.

Stock: every product, by name (the app groups them by status itself). `left` is the sum of stock moves and
can be below zero when more was sold than was on record (S14). out = 0 or less; low = at or below the
reorder level.
"""
from dataclasses import dataclass
from decimal import Decimal

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.ledger import india_today_start
from app.models import Customer, Product, Txn, customer_dues, product_stock
from app.money import to_money
from app.today import undone


@dataclass(frozen=True)
class Owing:
    id: str
    name: str
    due: Decimal
    limit: Decimal
    over_by: Decimal | None
    received_today: Decimal | None


@dataclass(frozen=True)
class Credit:
    total_due: Decimal
    customers_with_dues: int
    over_limit: int
    customers: list[Owing]


@dataclass(frozen=True)
class Left:
    id: str
    name: str
    left: int
    reorder_level: int
    status: str


def credit(session: Session, *, shop_id: str) -> Credit:
    received = dict(
        session.execute(
            select(Txn.customer_id, func.sum(Txn.total))
            .where(Txn.shop_id == shop_id, Txn.kind == "payment", Txn.at >= india_today_start(), ~undone())
            .group_by(Txn.customer_id)
        ).all()
    )
    rows = session.execute(
        select(Customer.id, Customer.name, Customer.credit_limit, customer_dues.c.due)
        .join(customer_dues, customer_dues.c.customer_id == Customer.id)
        .where(Customer.shop_id == shop_id, customer_dues.c.due > 0)
        .order_by(customer_dues.c.due.desc(), Customer.name, Customer.id)
    ).all()
    customers = []
    for customer_id, name, limit, due in rows:
        due, limit = to_money(due), to_money(limit)
        paid = received.get(customer_id)
        customers.append(
            Owing(
                id=customer_id,
                name=name,
                due=due,
                limit=limit,
                over_by=due - limit if due > limit else None,
                received_today=to_money(paid) if paid else None,
            )
        )
    return Credit(
        total_due=sum((c.due for c in customers), Decimal("0.00")),
        customers_with_dues=len(customers),
        over_limit=sum(1 for c in customers if c.over_by is not None),
        customers=customers,
    )


def _status(left: int, reorder_level: int) -> str:
    if left <= 0:
        return "out"
    return "low" if left <= reorder_level else "ok"


def stock(session: Session, *, shop_id: str) -> list[Left]:
    rows = session.execute(
        select(Product.id, Product.name, Product.reorder_level, product_stock.c.stock)
        .join(product_stock, product_stock.c.product_id == Product.id)
        .where(Product.shop_id == shop_id)
    ).all()
    products = [
        Left(id=pid, name=name, left=left, reorder_level=reorder, status=_status(left, reorder))
        for pid, name, reorder, left in rows
    ]
    return sorted(products, key=lambda p: (p.name.casefold(), p.id))  # by name, whatever the database collation
