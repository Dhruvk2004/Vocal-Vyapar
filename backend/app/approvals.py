"""The owner's answer to a helper's held sale (contract 4, R10, R11). Owner: Khushbu.

A held sale waits on its `approvals` row with its priced lines; nothing is in the ledger yet (app/ledger.py).
- Who reads it: the owner of its shop (S20), or the worker acting for the helper who asked (its 2-second poll).
- Past its 2 minutes a pending approval becomes `expired` when it is next read or decided; no scheduler.
- Approve writes the held lines to the ledger through `ledger.write_sale`, exactly as held, entered by the
  helper and approved by the owner. Reject writes nothing. Only the first answer counts: the status changes
  only while it is still `pending` (one UPDATE), so a second owner phone gets AlreadyDecided (R12).
- Once approved, the read also carries what contract 1's `saved` event needs (gap 1). Its due and stock
  warnings are counted as they were just before that sale, so every poll gives the same answer.
"""
from dataclasses import dataclass
from datetime import datetime, timezone
from decimal import Decimal

from sqlalchemy import func, select, update
from sqlalchemy.orm import Session

from app import ledger, rules
from app.models import Approval, CreditMove, Customer, Txn, User
from app.pricing import Line, Priced


class NotFound(Exception):
    """No such approval for this reader."""


class AlreadyDecided(Exception):
    """Approved or rejected already, from this phone or another."""


@dataclass(frozen=True)
class Saved:
    txn: Txn
    customer_balance: Decimal | None
    warnings: list[rules.Note]


@dataclass(frozen=True)
class Detail:
    approval: Approval
    helper: str
    customer: str | None
    lines: list[Line]
    limit: Decimal | None
    previous_due: Decimal | None
    this_credit: Decimal | None
    new_due: Decimal | None
    over_by: Decimal | None
    saved: Saved | None


def _now() -> datetime:
    return datetime.now(timezone.utc)


def find(session: Session, approval_id: str, *, shop_id: str, user_id: str, via: str) -> Approval:
    """The owner sees any approval of their shop; the worker only those of the helper it acts for."""
    approval = session.get(Approval, approval_id)
    if approval is None or approval.shop_id != shop_id:
        raise NotFound
    if via == "worker" and approval.helper_id != user_id:
        raise NotFound
    return _expire_if_due(session, approval)


def _expire_if_due(session: Session, approval: Approval) -> Approval:
    if approval.status == "pending" and approval.expires_at <= _now():
        session.execute(
            update(Approval)
            .where(Approval.id == approval.id, Approval.status == "pending")
            .values(status="expired", decided_at=approval.expires_at)
        )
        session.commit()
        session.refresh(approval)
    return approval


def decide(session: Session, approval: Approval, *, owner_id: str, approve: bool) -> str:
    """Answers `approved`, `rejected` or `expired`. Raises AlreadyDecided."""
    if approval.status == "expired":
        return "expired"
    if approval.status != "pending":
        raise AlreadyDecided
    status = "approved" if approve else "rejected"
    now = _now()
    changed = session.execute(
        update(Approval)
        .where(Approval.id == approval.id, Approval.status == "pending", Approval.expires_at > now)
        .values(status=status, decided_at=now, decided_by=owner_id)
    ).rowcount
    if changed == 0:  # another phone answered first, or the 2 minutes ran out just now
        session.rollback()
        session.refresh(approval)
        approval = _expire_if_due(session, approval)
        if approval.status == "expired":
            return "expired"
        raise AlreadyDecided
    if approve:
        ledger.write_sale(
            session,
            shop_id=approval.shop_id,
            entered_by=approval.helper_id,
            customer_id=approval.customer_id,
            payment=approval.payment,
            lines=ledger.lines_from_json(approval.lines),
            total=approval.total,
            draft_id=approval.draft_id,
            approval_id=approval.id,
            approved_by=owner_id,
        )
    session.commit()
    return status


def _due_before(session: Session, customer_id: str, before: datetime | None) -> Decimal:
    query = (
        select(func.coalesce(func.sum(CreditMove.delta), 0))
        .join(Txn, Txn.id == CreditMove.txn_id)
        .where(CreditMove.customer_id == customer_id)
    )
    if before is not None:
        query = query.where(Txn.at < before)
    return Decimal(session.scalar(query)).quantize(Decimal("0.01"))


def detail(session: Session, approval: Approval) -> Detail:
    """Everything S20 shows, and the saved sale once approved."""
    helper = session.scalar(select(User.name).where(User.id == approval.helper_id)) or "Helper"
    lines = ledger.lines_from_json(approval.lines)
    txn = session.scalar(select(Txn).where(Txn.approval_id == approval.id)) if approval.status == "approved" else None
    before = txn.at if txn is not None else None

    customer = session.get(Customer, approval.customer_id) if approval.customer_id else None
    limit = previous_due = this_credit = new_due = over_by = None
    if customer is not None:
        limit = customer.credit_limit
        previous_due = _due_before(session, customer.id, before)
        if approval.payment == "credit":
            this_credit = approval.total
            new_due = previous_due + this_credit
            over_by = new_due - limit if new_due > limit else None

    saved = None
    if txn is not None:
        balance = new_due if new_due is not None else previous_due
        warnings = rules.stock_warnings(session, approval.shop_id, Priced(lines=lines, total=approval.total), before)
        saved = Saved(txn, balance, warnings)
    return Detail(
        approval=approval,
        helper=helper,
        customer=customer.name if customer is not None else None,
        lines=lines,
        limit=limit,
        previous_due=previous_due,
        this_credit=this_credit,
        new_due=new_due,
        over_by=over_by,
        saved=saved,
    )
