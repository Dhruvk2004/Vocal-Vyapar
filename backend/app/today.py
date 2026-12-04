"""Today's entries and the owner's summary (S03, S04, S29). Owner: Khushbu.

"Today" is the India day, from midnight Asia/Kolkata (gap 4, R26), whatever clock Cloud Run keeps.

Entries, newest first: a helper gets their own, the owner the whole shop (from the membership).
- Each saved sale, payment and restock: `saved`, or `undone` once reversed. A reversal itself is never listed.
- Each held sale not approved: `pending` (with `approval_id`, so the owner can open it), `rejected`, or `expired`
  once its 2 minutes are up (gap 3). An approved one is listed once, as the sale it became.

Summary tiles, owner only, from saved entries not undone (gap 5, for Dhruv to confirm):
- sales_today = cash and credit sales; credit_given = credit sales; credit_repaid = payments;
  cash_in_drawer = cash sales + payments (no opening float).
- total_due and customers_with_dues count what customers owe now; an advance (a due below zero) is not a due.
"""
from collections import defaultdict
from dataclasses import dataclass
from datetime import datetime, timezone
from decimal import Decimal

from sqlalchemy import exists, func, select
from sqlalchemy.orm import Session, aliased

from app.ledger import india_time, india_today_start, lines_from_json
from app.models import Approval, Customer, Membership, Txn, TxnLine, User, customer_dues
from app.money import to_money

KINDS = ("sale", "payment", "restock")


@dataclass(frozen=True)
class Row:
    id: str
    kind: str
    time: datetime
    customer: str | None
    items: list[tuple[str, int]]
    amount: Decimal
    payment: str | None
    entered_by: str
    status: str
    approval_id: str | None


@dataclass(frozen=True)
class Tiles:
    sales_today: Decimal
    total_due: Decimal
    customers_with_dues: int
    cash_in_drawer: Decimal
    credit_given: Decimal
    credit_repaid: Decimal


def _undone():
    reversal = aliased(Txn)
    return exists().where(reversal.reverses_txn_id == Txn.id)


def _names(session: Session, user_ids: set[str]) -> dict[str, str]:
    """Each person's name, or "Owner" / "Helper" by role until they give one (contract 3)."""
    if not user_ids:
        return {}
    rows = session.execute(
        select(User.id, User.name, Membership.role)
        .outerjoin(Membership, Membership.user_id == User.id)
        .where(User.id.in_(user_ids))
    ).all()
    return {uid: name or (role or "helper").capitalize() for uid, name, role in rows}


def entries(session: Session, *, shop_id: str, user_id: str, role: str) -> list[Row]:
    since = india_today_start()
    now = datetime.now(timezone.utc)

    txn_query = (
        select(Txn, Customer.name, _undone().label("undone"))
        .outerjoin(Customer, Customer.id == Txn.customer_id)
        .where(Txn.shop_id == shop_id, Txn.kind.in_(KINDS), Txn.at >= since)
    )
    held_query = (
        select(Approval, Customer.name)
        .outerjoin(Customer, Customer.id == Approval.customer_id)
        .where(Approval.shop_id == shop_id, Approval.status != "approved", Approval.held_at >= since)
    )
    if role != "owner":
        txn_query = txn_query.where(Txn.entered_by == user_id)
        held_query = held_query.where(Approval.helper_id == user_id)
    txns = session.execute(txn_query).all()
    holds = session.execute(held_query).all()

    lines: dict[str, list[tuple[str, int]]] = defaultdict(list)
    if txns:
        for txn_id, name, qty in session.execute(
            select(TxnLine.txn_id, TxnLine.name, TxnLine.qty)
            .where(TxnLine.txn_id.in_([t.id for t, _, _ in txns]))
            .order_by(TxnLine.id)
        ):
            lines[txn_id].append((name, qty))
    names = _names(session, {t.entered_by for t, _, _ in txns if t.entered_by} | {a.helper_id for a, _ in holds})

    rows = [
        Row(
            id=t.id,
            kind=t.kind,
            time=india_time(t.at),
            customer=customer,
            items=lines[t.id],
            amount=to_money(t.total),
            payment="cash" if t.kind == "payment" else t.payment,
            entered_by=names.get(t.entered_by, "Helper"),
            status="undone" if undone else "saved",
            approval_id=None,
        )
        for t, customer, undone in txns
    ]
    for a, customer in holds:
        status = "expired" if a.status == "pending" and a.expires_at <= now else a.status
        rows.append(
            Row(
                id=a.id,
                kind="sale",
                time=india_time(a.held_at),
                customer=customer,
                items=[(line.name, line.qty) for line in lines_from_json(a.lines)],
                amount=to_money(a.total),
                payment=a.payment,
                entered_by=names.get(a.helper_id, "Helper"),
                status=status,
                approval_id=a.id if status == "pending" else None,
            )
        )
    rows.sort(key=lambda r: (r.time, r.id), reverse=True)
    return rows


def tiles(session: Session, *, shop_id: str) -> Tiles:
    since = india_today_start()
    sums = dict(
        (key, to_money(total))
        for key, total in session.execute(
            select(Txn.kind + ":" + func.coalesce(Txn.payment, ""), func.sum(Txn.total))
            .where(Txn.shop_id == shop_id, Txn.kind.in_(("sale", "payment")), Txn.at >= since, ~_undone())
            .group_by(Txn.kind, Txn.payment)
        ).all()
    )
    zero = Decimal("0.00")
    cash_sales, credit_sales = sums.get("sale:cash", zero), sums.get("sale:credit", zero)
    payments = sum((v for k, v in sums.items() if k.startswith("payment:")), zero)
    total_due, owing = session.execute(
        select(func.coalesce(func.sum(customer_dues.c.due), 0), func.count())
        .where(customer_dues.c.shop_id == shop_id, customer_dues.c.due > 0)
    ).one()
    return Tiles(
        sales_today=cash_sales + credit_sales,
        total_due=to_money(total_due),
        customers_with_dues=owing,
        cash_in_drawer=cash_sales + payments,
        credit_given=credit_sales,
        credit_repaid=payments,
    )
