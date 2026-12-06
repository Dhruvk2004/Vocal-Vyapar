"""One customer's statement (S28), owner only. Owner: Khushbu.

Lines, oldest first, so `running_due` reads down the page:
- `opening`: the seed's opening due, when there was one (the shop's opening entry, by the owner);
- every saved entry for this customer: sales (credit or cash), payments, and `undo` for a reversal, which
  shows the items of the entry it undid;
- a held sale is not on it until approved; then it is its sale, with `approved_by`.
`amount` is the entry's money, never negative (the opening line: that customer's opening due).
`running_due` is the due after the line: the sum of this customer's credit moves so far, so a cash sale
leaves it unchanged and an advance runs below zero. The last one always equals `due`.
"""
from collections import defaultdict
from dataclasses import dataclass
from datetime import datetime
from decimal import Decimal

from sqlalchemy import func, or_, select
from sqlalchemy.orm import Session

from app.ledger import india_time
from app.models import CreditMove, Customer, Txn, TxnLine, customer_dues
from app.money import to_money
from app.today import names

KIND = {"opening": "opening", "sale": "sale", "payment": "payment", "reversal": "undo"}


class NotFound(Exception):
    pass


@dataclass(frozen=True)
class Line:
    txn_id: str
    time: datetime
    kind: str
    amount: Decimal
    items: list[tuple[str, int]]
    entered_by: str
    approved_by: str | None
    running_due: Decimal


@dataclass(frozen=True)
class Statement:
    id: str
    name: str
    due: Decimal
    limit: Decimal
    lines: list[Line]


def statement(session: Session, *, shop_id: str, customer_id: str) -> Statement:
    customer = session.scalar(select(Customer).where(Customer.id == customer_id, Customer.shop_id == shop_id))
    if customer is None:
        raise NotFound
    due = session.scalar(select(customer_dues.c.due).where(customer_dues.c.customer_id == customer_id))

    moved = (
        select(CreditMove.txn_id, func.sum(CreditMove.delta).label("delta"))
        .where(CreditMove.customer_id == customer_id)
        .group_by(CreditMove.txn_id)
        .subquery()
    )
    rows = session.execute(
        select(Txn, func.coalesce(moved.c.delta, 0))
        .outerjoin(moved, moved.c.txn_id == Txn.id)
        .where(
            Txn.shop_id == shop_id,
            Txn.kind.in_(KIND),
            or_(Txn.customer_id == customer_id, moved.c.txn_id.is_not(None)),
        )
        .order_by(Txn.at, Txn.id)
    ).all()

    # An undo shows what it undid: the items of the entry it reverses.
    item_source = {t.id: t.reverses_txn_id or t.id for t, _ in rows}
    items: dict[str, list[tuple[str, int]]] = defaultdict(list)
    if rows:
        for txn_id, name, qty in session.execute(
            select(TxnLine.txn_id, TxnLine.name, TxnLine.qty)
            .where(TxnLine.txn_id.in_(set(item_source.values())))
            .order_by(TxnLine.id)
        ):
            items[txn_id].append((name, qty))
    people = names(session, {uid for t, _ in rows for uid in (t.entered_by, t.approved_by) if uid})

    lines, running = [], Decimal("0.00")
    for t, delta in rows:
        delta = to_money(delta)
        running += delta
        lines.append(
            Line(
                txn_id=t.id,
                time=india_time(t.at),
                kind=KIND[t.kind],
                amount=abs(delta) if t.kind == "opening" else to_money(t.total),
                items=items[item_source[t.id]],
                entered_by=people.get(t.entered_by, "Helper") if t.entered_by else "Owner",  # the seed's opening: the owner's
                approved_by=people.get(t.approved_by, "Owner") if t.approved_by else None,
                running_due=running,
            )
        )
    return Statement(
        id=customer.id, name=customer.name, due=to_money(due or 0), limit=to_money(customer.credit_limit), lines=lines
    )
