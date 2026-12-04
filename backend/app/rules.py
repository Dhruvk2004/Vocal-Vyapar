"""The rules a sale is checked against before it is saved (contract 4, Q4–Q9, R17, R26).

check_rules answers with `evaluate`; commit runs the very same function again on the server (app/ledger.py), so
nothing the worker sends is trusted.

Holds, for a helper's sale only (the owner's same breaks come back as warnings, Q9):
- `credit_over_limit`: a credit sale that takes the customer's due above their limit (at the limit is fine).
- `unusual_rate`: a spoken price more than 25% from the list price (Q5).
- `unknown_customer`: a credit sale to a customer added by voice (add_customer) with no sale saved yet (R17).

Warnings, for everyone, never blocking:
- `out_of_stock`: 0 or less left on record after this sale (allowed: stock can go below zero).
- `low_stock`: at or below the product's reorder level after this sale.
- `likely_duplicate`: the same customer (or both walk-ins), items, quantities and total, saved in the last
  10 minutes and not undone (Q4). commit then needs `confirm_duplicate: true`.
"""
from collections import Counter
from collections.abc import Sequence
from dataclasses import dataclass, field
from datetime import datetime, timedelta
from decimal import Decimal

from sqlalchemy import exists, func, select
from sqlalchemy.orm import Session, aliased

from app.models import Customer, Product, StockMove, Txn, TxnLine, customer_dues, product_stock
from app.money import money_str, to_money
from app.pricing import Priced, price

UNUSUAL_RATE = Decimal("0.25")
DUPLICATE_WINDOW = timedelta(minutes=10)


class CreditNeedsCustomer(Exception):
    """A credit sale must name the customer who owes it."""


class UnknownCustomer(Exception):
    """A customer_id that isn't in the caller's shop."""


@dataclass(frozen=True)
class Note:
    code: str
    message: str


@dataclass
class Verdict:
    priced: Priced
    needs_approval: bool = False
    reasons: list[str] = field(default_factory=list)
    warnings: list[Note] = field(default_factory=list)
    customer: Customer | None = None
    due_before: Decimal | None = None
    due_after: Decimal | None = None
    credit_limit: Decimal | None = None
    over_by: Decimal | None = None

    @property
    def total(self) -> Decimal:
        return self.priced.total


def rupees(amount: Decimal) -> str:
    return f"₹{money_str(amount)}"


def customer_with_due(session: Session, shop_id: str, customer_id: str) -> tuple[Customer, Decimal]:
    row = session.execute(
        select(Customer, customer_dues.c.due)
        .join(customer_dues, customer_dues.c.customer_id == Customer.id)
        .where(Customer.id == customer_id, Customer.shop_id == shop_id)
    ).first()
    if row is None:
        raise UnknownCustomer(customer_id)
    return row[0], to_money(row[1])


def _has_saved_sale(session: Session, customer_id: str) -> bool:
    return bool(session.scalar(select(exists().where(Txn.customer_id == customer_id, Txn.kind == "sale"))))


def stock_warnings(session: Session, shop_id: str, priced: Priced, before: datetime | None = None) -> list[Note]:
    """Low and out of stock after this sale. With `before`, stock is counted from the moves saved before that
    moment, so a sale saved earlier (an approved one) gets the same warnings every time it is read."""
    wanted = Counter()
    names: dict[str, str] = {}
    for line in priced.lines:
        wanted[line.product_id] += line.qty
        names[line.product_id] = line.name
    if before is None:
        rows = session.execute(
            select(Product.id, Product.reorder_level, product_stock.c.stock)
            .join(product_stock, product_stock.c.product_id == Product.id)
            .where(Product.id.in_(wanted), Product.shop_id == shop_id)
        ).all()
        levels = {pid: (reorder, stock) for pid, reorder, stock in rows}
    else:
        moved = dict(
            session.execute(
                select(StockMove.product_id, func.sum(StockMove.delta))
                .join(Txn, Txn.id == StockMove.txn_id)
                .where(StockMove.product_id.in_(wanted), Txn.shop_id == shop_id, Txn.at < before)
                .group_by(StockMove.product_id)
            ).all()
        )
        reorders = session.execute(
            select(Product.id, Product.reorder_level).where(Product.id.in_(wanted), Product.shop_id == shop_id)
        ).all()
        levels = {pid: (reorder, int(moved.get(pid, 0))) for pid, reorder in reorders}
    out = []
    for pid, qty in wanted.items():  # in the order the products were first said
        reorder, stock = levels[pid]
        left = stock - qty
        if left <= 0:
            out.append(Note("out_of_stock", f"{names[pid]}: {stock} on record, {left} after this sale."))
        elif left <= reorder:
            out.append(Note("low_stock", f"{names[pid]}: only {left} left after this sale."))
    return out


def find_duplicate(session: Session, shop_id: str, customer_id: str | None, priced: Priced) -> Txn | None:
    """The latest sale in the last 10 minutes with the same customer, items, quantities and total, not undone."""
    wanted = Counter()
    for line in priced.lines:
        wanted[line.product_id] += line.qty
    reversal = aliased(Txn)
    same_customer = Txn.customer_id.is_(None) if customer_id is None else Txn.customer_id == customer_id
    candidates = session.scalars(
        select(Txn)
        .where(
            Txn.shop_id == shop_id,
            Txn.kind == "sale",
            same_customer,
            Txn.total == priced.total,
            Txn.at > func.now() - DUPLICATE_WINDOW,
            ~exists().where(reversal.reverses_txn_id == Txn.id),
        )
        .order_by(Txn.at.desc())
    ).all()
    for txn in candidates:
        saved = Counter()
        for product_id, qty in session.execute(select(TxnLine.product_id, TxnLine.qty).where(TxnLine.txn_id == txn.id)):
            saved[product_id] += qty
        if saved == wanted:
            return txn
    return None


def _when(session: Session, txn: Txn) -> str:
    seconds = session.scalar(select(func.extract("epoch", func.now() - Txn.at)).where(Txn.id == txn.id))
    minutes = max(0, int(seconds // 60))
    return "just now" if minutes == 0 else "1 minute ago" if minutes == 1 else f"{minutes} minutes ago"


def evaluate(session: Session, *, shop_id: str, role: str, customer_id: str | None, items: Sequence, payment: str) -> Verdict:
    """Raises UnknownProduct, UnknownCustomer or CreditNeedsCustomer."""
    if payment == "credit" and customer_id is None:
        raise CreditNeedsCustomer
    priced = price(session, shop_id, items)
    verdict = Verdict(priced=priced)
    breaks: list[Note] = []

    if customer_id is not None:
        customer, due = customer_with_due(session, shop_id, customer_id)
        verdict.customer, verdict.due_before = customer, due
        if payment == "credit":
            limit = to_money(customer.credit_limit)
            verdict.due_after = to_money(due + priced.total)
            verdict.credit_limit = limit
            if verdict.due_after > limit:
                verdict.over_by = to_money(verdict.due_after - limit)
                breaks.append(
                    Note(
                        "credit_over_limit",
                        f"{customer.name} will owe {rupees(verdict.due_after)}, "
                        f"{rupees(verdict.over_by)} over the {rupees(limit)} limit.",
                    )
                )
            if customer.added_by is not None and not _has_saved_sale(session, customer.id):
                breaks.append(Note("unknown_customer", f"{customer.name} is a new customer with no sale saved yet."))

    for line in priced.lines:
        if line.list_price and abs(line.unit_price - line.list_price) / line.list_price > UNUSUAL_RATE:
            direction = "above" if line.unit_price > line.list_price else "below"
            breaks.append(
                Note(
                    "unusual_rate",
                    f"{line.name} at {rupees(line.unit_price)} is far {direction} the list price of {rupees(line.list_price)}.",
                )
            )
            break  # one reason is enough to hold; the read-back names the price

    # Same order for both roles: a likely duplicate first, then rule breaks, then stock.
    duplicate = find_duplicate(session, shop_id, customer_id, priced)
    if duplicate is not None:
        who = verdict.customer.name if verdict.customer else "a walk-in"
        verdict.warnings.append(
            Note(
                "likely_duplicate",
                f"The same sale to {who} for {rupees(priced.total)} was saved {_when(session, duplicate)}.",
            )
        )
    if role == "helper":
        verdict.reasons = list(dict.fromkeys(b.code for b in breaks))
        verdict.needs_approval = bool(verdict.reasons)
    else:
        verdict.warnings.extend(breaks)
    verdict.warnings.extend(stock_warnings(session, shop_id, priced))
    return verdict
