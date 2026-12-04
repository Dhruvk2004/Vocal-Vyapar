"""Exact sale prices (owner: Khushbu). The model never does this arithmetic (AGENTS.md rule 4).

calculate_total answers with it; check_rules and commit price the sale again with the same function and
never trust numbers sent in. Prices come from the product list unless someone spoke a different price
(Q5); check_rules decides whether that price is unusual.
"""
from collections.abc import Sequence
from dataclasses import dataclass
from decimal import Decimal

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models import Product
from app.money import to_money


class UnknownProduct(Exception):
    """A product_id that isn't in the caller's shop."""

    def __init__(self, product_id: str) -> None:
        super().__init__(product_id)
        self.product_id = product_id


@dataclass(frozen=True)
class Line:
    product_id: str
    name: str
    qty: int
    unit_price: Decimal
    list_price: Decimal
    line_total: Decimal

    @property
    def spoken_price(self) -> bool:
        return self.unit_price != self.list_price


@dataclass(frozen=True)
class Priced:
    lines: list[Line]
    total: Decimal


def price(session: Session, shop_id: str, items: Sequence) -> Priced:
    """`items` have product_id, qty and an optional unit_price (a 2-place string). Lines keep the order
    and repeats they came in; each line total and the total are rounded half up to paise."""
    ids = {item.product_id for item in items}
    products = {
        p.id: p for p in session.scalars(select(Product).where(Product.id.in_(ids), Product.shop_id == shop_id))
    }
    lines = []
    for item in items:
        product = products.get(item.product_id)
        if product is None:
            raise UnknownProduct(item.product_id)
        unit = to_money(item.unit_price) if item.unit_price is not None else to_money(product.unit_price)
        lines.append(
            Line(
                product_id=product.id,
                name=product.name,
                qty=item.qty,
                unit_price=unit,
                list_price=to_money(product.unit_price),
                line_total=to_money(unit * item.qty),
            )
        )
    return Priced(lines=lines, total=to_money(sum((line.line_total for line in lines), Decimal("0"))))
