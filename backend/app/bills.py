"""A saved sale's bill, as the customer sees it (S23). Owner: Khushbu.

Only a sale that is saved and not undone has a bill, from the caller's shop; a helper opens only the sales
they spoke. A payment, a restock, a held sale (its approval id), an undone sale, a reversal, the opening
entry or another shop's entry is not found. Any day's sale opens, not only today's.

The dues are as they stood when the sale was saved, so a bill never changes later:
- previous_due: the customer's due from every entry before this one;
- this_credit: the sale's total, on a credit sale only;
- total_due: previous_due + this_credit (the due unchanged on a cash sale).
A walk-in sale has no customer and no dues.
"""
from dataclasses import dataclass
from datetime import datetime
from decimal import Decimal

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.ledger import india_time
from app.models import CreditMove, Customer, Shop, Txn, TxnLine
from app.money import to_money
from app.today import names, undone


class NotFound(Exception):
    pass


@dataclass(frozen=True)
class Item:
    name: str
    qty: int
    unit_price: Decimal
    line_total: Decimal


@dataclass(frozen=True)
class Bill:
    entry_id: str
    shop_name: str
    customer: str | None
    time: datetime
    entered_by: str
    items: list[Item]
    total: Decimal
    payment: str
    previous_due: Decimal | None
    this_credit: Decimal | None
    total_due: Decimal | None


def bill(session: Session, *, entry_id: str, shop_id: str, user_id: str, role: str) -> Bill:
    query = select(Txn, Shop.name).join(Shop, Shop.id == Txn.shop_id).where(
        Txn.id == entry_id, Txn.shop_id == shop_id, Txn.kind == "sale", ~undone()
    )
    if role != "owner":
        query = query.where(Txn.entered_by == user_id)
    found = session.execute(query).one_or_none()
    if found is None:
        raise NotFound
    txn, shop_name = found

    items = [
        Item(name=name, qty=qty, unit_price=to_money(price), line_total=to_money(line_total))
        for name, qty, price, line_total in session.execute(
            select(TxnLine.name, TxnLine.qty, TxnLine.unit_price, TxnLine.line_total)
            .where(TxnLine.txn_id == txn.id)
            .order_by(TxnLine.id)
        )
    ]
    customer = previous = this_credit = after = None
    if txn.customer_id is not None:
        customer = session.scalar(select(Customer.name).where(Customer.id == txn.customer_id))
        previous = to_money(
            session.scalar(
                select(func.coalesce(func.sum(CreditMove.delta), 0))
                .join(Txn, Txn.id == CreditMove.txn_id)
                .where(CreditMove.customer_id == txn.customer_id, Txn.at < txn.at)
            )
        )
        this_credit = to_money(txn.total) if txn.payment == "credit" else None
        after = previous + (this_credit or Decimal("0.00"))
    return Bill(
        entry_id=txn.id,
        shop_name=shop_name,
        customer=customer,
        time=india_time(txn.at),
        entered_by=names(session, {txn.entered_by}).get(txn.entered_by, "Helper") if txn.entered_by else "Helper",
        items=items,
        total=to_money(txn.total),
        payment=txn.payment,
        previous_due=previous,
        this_credit=this_credit,
        total_due=after,
    )
