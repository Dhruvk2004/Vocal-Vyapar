"""Saving a sale, or holding it for the owner (contract 4, Q3, R25). Owner: Khushbu.

`commit` prices and checks the sale again with app/rules.py and never trusts numbers sent in. Then:
- the same `draft_id` again returns the first answer and saves nothing new (a retry after a barge-in);
- a likely duplicate needs `confirm_duplicate` (409 until then), before anything else happens;
- a helper's rule break is stored on an approval, with the priced lines, and nothing reaches the ledger;
- otherwise one database transaction writes the entry, its lines, a stock move per line and, for credit,
  a credit move. The ledger tables are append-only (app/db.py).

`write_sale` is the one writer of sales: the owner's approve (P4) calls it with the held lines.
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
from app.models import Approval, CreditMove, StockMove, Txn, TxnLine, customer_dues
from app.money import to_money
from app.pricing import Line

APPROVAL_WAIT = timedelta(minutes=2)  # R10
INDIA = ZoneInfo("Asia/Kolkata")  # every time on the wire carries +05:30 (contract 2)


def india_time(moment: datetime) -> datetime:
    return moment.astimezone(INDIA)


class ConfirmDuplicate(Exception):
    """check_rules found a likely duplicate and the caller hasn't confirmed it yet."""


@dataclass(frozen=True)
class SavedSale:
    txn: Txn
    customer_balance: Decimal | None
    warnings: list[rules.Note]


@dataclass(frozen=True)
class HeldSale:
    approval: Approval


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
        id=f"t-{secrets.token_hex(5)}",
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


def _earlier(session: Session, shop_id: str, draft_id: str) -> SavedSale | HeldSale | None:
    """The first answer for this draft_id, if there was one."""
    txn = session.scalar(select(Txn).where(Txn.shop_id == shop_id, Txn.draft_id == draft_id))
    if txn is not None:
        return SavedSale(txn, due_of(session, txn.customer_id), [])
    approval = session.scalar(select(Approval).where(Approval.shop_id == shop_id, Approval.draft_id == draft_id))
    if approval is not None:
        return HeldSale(approval)
    return None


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
    """Raises UnknownProduct, rules.UnknownCustomer, rules.CreditNeedsCustomer or ConfirmDuplicate."""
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
