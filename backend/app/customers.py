"""Adding a customer the agent couldn't find (R17)."""
import secrets
from dataclasses import dataclass
from decimal import Decimal

from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.models import Customer, CustomerAlias, Shop, customer_dues
from app.text import fold


@dataclass(frozen=True)
class Added:
    customer: Customer
    due: Decimal
    is_new: bool


def _by_alias(session: Session, shop_id: str, folded: str) -> Added | None:
    row = session.execute(
        select(Customer, customer_dues.c.due)
        .join(CustomerAlias, CustomerAlias.customer_id == Customer.id)
        .join(customer_dues, customer_dues.c.customer_id == Customer.id)
        .where(CustomerAlias.shop_id == shop_id, CustomerAlias.folded == folded)
    ).first()
    return Added(row[0], row[1], False) if row else None


def add_customer(session: Session, shop_id: str, name: str, added_by: str) -> Added:
    """A new customer with the shop's default credit limit and nothing due. If the name is already one of
    this shop's customers (the same name said again, or a retry after a barge-in), that customer comes
    back with is_new False instead of a second one."""
    name = " ".join(name.split())
    folded = fold(name)
    existing = _by_alias(session, shop_id, folded)
    if existing:
        return existing
    shop = session.get(Shop, shop_id)
    customer = Customer(
        id=f"c-{secrets.token_hex(4)}",
        shop_id=shop_id,
        name=name,
        credit_limit=shop.default_credit_limit,
        added_by=added_by,
    )
    session.add(customer)
    session.flush()
    session.add(CustomerAlias(shop_id=shop_id, customer_id=customer.id, alias=name, folded=folded, script="name"))
    try:
        session.commit()
    except IntegrityError:  # the same name added twice at once: keep the first
        session.rollback()
        return _by_alias(session, shop_id, folded)
    return Added(customer, Decimal("0.00"), True)
