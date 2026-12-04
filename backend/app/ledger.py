"""Saving a sale, or holding it for the owner (contract 4, Q3, R25). Owner: Khushbu.

`commit` prices and checks the sale again with app/rules.py and never trusts numbers sent in. Then:
- the same `draft_id` again returns the first answer and saves nothing new (a retry after a barge-in);
- a likely duplicate needs `confirm_duplicate` (409 until then), before anything else happens;
- a helper's rule break is stored on an approval, with the priced lines, and nothing reaches the ledger;
- otherwise one database transaction writes the entry, its lines, a stock move per line and, for credit,
  a credit move. The ledger tables are append-only (app/db.py).

`write_sale` is the one writer of sales: the owner's approve (P4) calls it with the held lines.

`record_payment` and `restock` (Q8, R26) are never held, for either role, and save in one transaction too:
- a payment is a `payment` entry (cash) and a credit move of minus the amount; more than the due is kept as
  an advance (the due goes below zero) and comes back with an `advance` warning (Q6);
- a restock is a `restock` entry with a line and a stock move of plus the qty per item. No buy price is kept,
  so its lines and total are 0.00.

A `draft_id` names one entry of one kind. Sent again for the same kind it returns the first answer; sent for
another kind (a sale's `draft_id` as a payment, say) it raises DraftUsed and saves nothing.
"""
import secrets
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from decimal import Decimal
from zoneinfo import ZoneInfo

from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app import rules
from app.models import Approval, CreditMove, Product, StockMove, Txn, TxnLine, customer_dues, product_stock
from app.money import to_money
from app.pricing import Line, UnknownProduct

APPROVAL_WAIT = timedelta(minutes=2)  # R10
INDIA = ZoneInfo("Asia/Kolkata")  # every time on the wire carries +05:30 (contract 2)


def india_time(moment: datetime) -> datetime:
    return moment.astimezone(INDIA)


class ConfirmDuplicate(Exception):
    """check_rules found a likely duplicate and the caller hasn't confirmed it yet."""


class DraftUsed(Exception):
    """This draft_id already saved or held an entry of another kind."""


class AmountNotPositive(Exception):
    """A payment of 0.00."""


@dataclass(frozen=True)
class SavedSale:
    txn: Txn
    customer_balance: Decimal | None
    warnings: list[rules.Note]


@dataclass(frozen=True)
class HeldSale:
    approval: Approval


@dataclass(frozen=True)
class SavedPayment:
    txn: Txn
    customer_balance: Decimal
    warnings: list[rules.Note]


@dataclass(frozen=True)
class RestockedLine:
    product_id: str
    name: str
    qty: int
    stock_left: int


@dataclass(frozen=True)
class SavedRestock:
    txn: Txn
    items: list[RestockedLine]


def _txn_id() -> str:
    return f"t-{secrets.token_hex(5)}"


def lines_to_json(lines: list[Line]) -> list[dict]:
    """How an approval keeps the priced lines: money as 2-place strings, never floats."""
    return [
        {
            "product_id": line.product_id,
            "name": line.name,
            "qty": line.qty,
            "unit_price": f"{line.unit_price:.2f}",
            "list_price": f"{line.list_price:.2f}",
            "line_total": f"{line.line_total:.2f}",
        }
        for line in lines
    ]


def lines_from_json(rows: list[dict]) -> list[Line]:
    return [
        Line(
            product_id=row["product_id"],
            name=row["name"],
            qty=row["qty"],
            unit_price=Decimal(row["unit_price"]),
            list_price=Decimal(row["list_price"]),
            line_total=Decimal(row["line_total"]),
        )
        for row in rows
    ]


def due_of(session: Session, customer_id: str | None) -> Decimal | None:
    if customer_id is None:
        return None
    return to_money(session.scalar(select(customer_dues.c.due).where(customer_dues.c.customer_id == customer_id)))


def write_sale(
    session: Session,
    *,
    shop_id: str,
    entered_by: str,
    customer_id: str | None,
    payment: str,
    lines: list[Line],
    total: Decimal,
    draft_id: str,
    approval_id: str | None = None,
    approved_by: str | None = None,
) -> Txn:
    """Adds the entry, its lines and its moves to the session. The caller commits."""
    txn = Txn(
        id=_txn_id(),
        shop_id=shop_id,
        kind="sale",
        customer_id=customer_id,
        payment=payment,
        total=total,
        entered_by=entered_by,
        approved_by=approved_by,
        approval_id=approval_id,
        draft_id=draft_id,
    )
    session.add(txn)
    session.flush()
    for line in lines:
        session.add(
            TxnLine(
                txn_id=txn.id,
                product_id=line.product_id,
                name=line.name,
                qty=line.qty,
                unit_price=line.unit_price,
                line_total=line.line_total,
            )
        )
        session.add(StockMove(txn_id=txn.id, product_id=line.product_id, delta=-line.qty))
    if payment == "credit":
        session.add(CreditMove(txn_id=txn.id, customer_id=customer_id, delta=total))
    return txn


def _entry_for_draft(session: Session, shop_id: str, draft_id: str) -> Txn | Approval | None:
    """Whatever this draft_id saved or held, if anything."""
    txn = session.scalar(select(Txn).where(Txn.shop_id == shop_id, Txn.draft_id == draft_id))
    if txn is not None:
        return txn
    return session.scalar(select(Approval).where(Approval.shop_id == shop_id, Approval.draft_id == draft_id))


def _earlier(session: Session, shop_id: str, draft_id: str) -> SavedSale | HeldSale | None:
    """The first answer for this sale's draft_id, if there was one."""
    entry = _entry_for_draft(session, shop_id, draft_id)
    if entry is None:
        return None
    if isinstance(entry, Approval):
        return HeldSale(entry)
    if entry.kind != "sale":
        raise DraftUsed
    return SavedSale(entry, due_of(session, entry.customer_id), [])


def commit_sale(
    session: Session,
    *,
    shop_id: str,
    user_id: str,
    role: str,
    draft_id: str,
    customer_id: str | None,
    items,
    payment: str,
    confirm_duplicate: bool,
) -> SavedSale | HeldSale:
    """Raises UnknownProduct, rules.UnknownCustomer, rules.CreditNeedsCustomer, ConfirmDuplicate or DraftUsed."""
    earlier = _earlier(session, shop_id, draft_id)
    if earlier is not None:
        return earlier
    verdict = rules.evaluate(
        session, shop_id=shop_id, role=role, customer_id=customer_id, items=items, payment=payment
    )
    warnings = [w for w in verdict.warnings if w.code != "likely_duplicate"]
    if len(warnings) != len(verdict.warnings) and not confirm_duplicate:
        raise ConfirmDuplicate
    try:
        if verdict.needs_approval:
            approval = Approval(
                id=f"a-{secrets.token_hex(5)}",
                shop_id=shop_id,
                draft_id=draft_id,
                helper_id=user_id,
                customer_id=customer_id,
                payment=payment,
                total=verdict.total,
                lines=lines_to_json(verdict.priced.lines),
                reasons=verdict.reasons,
                status="pending",
                expires_at=datetime.now(timezone.utc) + APPROVAL_WAIT,
            )
            session.add(approval)
            session.commit()
            return HeldSale(approval)
        txn = write_sale(
            session,
            shop_id=shop_id,
            entered_by=user_id,
            customer_id=customer_id,
            payment=payment,
            lines=verdict.priced.lines,
            total=verdict.total,
            draft_id=draft_id,
        )
        session.commit()
    except IntegrityError:  # the same draft_id committed twice at once: the first one stands
        session.rollback()
        first = _earlier(session, shop_id, draft_id)
        if first is None:
            raise
        return first
    return SavedSale(txn, due_of(session, customer_id), warnings)


# ---- payments ---------------------------------------------------------------------------------------


def _advance(name: str, due_before: Decimal, amount: Decimal) -> list[rules.Note]:
    after = due_before - amount
    if after >= 0:
        return []
    if due_before <= 0:
        return [rules.Note("advance", f"{name} owed nothing; the {rules.rupees(amount)} is kept as an advance.")]
    return [
        rules.Note(
            "advance",
            f"{name} owed {rules.rupees(due_before)}; the extra {rules.rupees(-after)} is kept as an advance.",
        )
    ]


def _earlier_payment(session: Session, shop_id: str, draft_id: str) -> SavedPayment | None:
    entry = _entry_for_draft(session, shop_id, draft_id)
    if entry is None:
        return None
    if isinstance(entry, Approval) or entry.kind != "payment":
        raise DraftUsed
    return SavedPayment(entry, due_of(session, entry.customer_id), [])


def record_payment(
    session: Session, *, shop_id: str, user_id: str, draft_id: str, customer_id: str, amount: Decimal
) -> SavedPayment:
    """Raises AmountNotPositive, rules.UnknownCustomer or DraftUsed."""
    earlier = _earlier_payment(session, shop_id, draft_id)
    if earlier is not None:
        return earlier
    if amount <= 0:
        raise AmountNotPositive
    customer, due_before = rules.customer_with_due(session, shop_id, customer_id)
    try:
        txn = Txn(
            id=_txn_id(),
            shop_id=shop_id,
            kind="payment",
            customer_id=customer_id,
            payment="cash",
            total=amount,
            entered_by=user_id,
            draft_id=draft_id,
        )
        session.add(txn)
        session.flush()
        session.add(CreditMove(txn_id=txn.id, customer_id=customer_id, delta=-amount))
        session.commit()
    except IntegrityError:  # the same draft_id sent twice at once: the first one stands
        session.rollback()
        first = _earlier_payment(session, shop_id, draft_id)
        if first is None:
            raise
        return first
    return SavedPayment(txn, due_of(session, customer_id), _advance(customer.name, due_before, amount))


# ---- restock ----------------------------------------------------------------------------------------


def _with_stock(session: Session, lines: list[tuple[str, str, int]]) -> list[RestockedLine]:
    """Each line with its product's stock now, after the whole restock."""
    ids = {product_id for product_id, _, _ in lines}
    left = dict(
        session.execute(
            select(product_stock.c.product_id, product_stock.c.stock).where(product_stock.c.product_id.in_(ids))
        ).all()
    )
    return [RestockedLine(product_id, name, qty, left[product_id]) for product_id, name, qty in lines]


def _earlier_restock(session: Session, shop_id: str, draft_id: str) -> SavedRestock | None:
    entry = _entry_for_draft(session, shop_id, draft_id)
    if entry is None:
        return None
    if isinstance(entry, Approval) or entry.kind != "restock":
        raise DraftUsed
    lines = session.execute(
        select(TxnLine.product_id, TxnLine.name, TxnLine.qty).where(TxnLine.txn_id == entry.id).order_by(TxnLine.id)
    ).all()
    return SavedRestock(entry, _with_stock(session, [tuple(line) for line in lines]))


def restock(session: Session, *, shop_id: str, user_id: str, draft_id: str, items) -> SavedRestock:
    """`items` have product_id and qty. Raises UnknownProduct or DraftUsed."""
    earlier = _earlier_restock(session, shop_id, draft_id)
    if earlier is not None:
        return earlier
    ids = {item.product_id for item in items}
    names = dict(session.execute(select(Product.id, Product.name).where(Product.id.in_(ids), Product.shop_id == shop_id)).all())
    for item in items:
        if item.product_id not in names:
            raise UnknownProduct(item.product_id)
    zero = Decimal("0.00")
    try:
        txn = Txn(id=_txn_id(), shop_id=shop_id, kind="restock", total=zero, entered_by=user_id, draft_id=draft_id)
        session.add(txn)
        session.flush()
        for item in items:
            session.add(
                TxnLine(
                    txn_id=txn.id,
                    product_id=item.product_id,
                    name=names[item.product_id],
                    qty=item.qty,
                    unit_price=zero,
                    line_total=zero,
                )
            )
            session.add(StockMove(txn_id=txn.id, product_id=item.product_id, delta=item.qty))
        session.commit()
    except IntegrityError:  # the same draft_id sent twice at once: the first one stands
        session.rollback()
        first = _earlier_restock(session, shop_id, draft_id)
        if first is None:
            raise
        return first
    return SavedRestock(txn, _with_stock(session, [(item.product_id, names[item.product_id], item.qty) for item in items]))
