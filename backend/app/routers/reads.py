"""Read endpoints for the app's screens (contract 2, A → C) and the approval loop (contract 4)."""
from typing import Annotated

from fastapi import APIRouter, HTTPException, Path

from app import approvals, bills, ledger, lists, statement, today
from app.deps import AppMember, ApprovalReader, Owner, SessionDep
from app.money import money_str
from app.routers._stub import errors
from app.schemas import reads as r
from app.schemas.common import RuleWarning

router = APIRouter(tags=["reads"])

_MEMBER = {"_401": "unauthenticated", "_403": "not_member"}
_OWNER = {"_401": "unauthenticated", "_403": "not_member | owner_only"}

Id = Annotated[str, Path(min_length=1, max_length=64)]
NOT_FOUND = HTTPException(status_code=404, detail="not_found")
ALREADY_DECIDED = HTTPException(status_code=409, detail="already_decided")


@router.get("/entries/today", response_model=r.EntriesToday, responses=errors(**_MEMBER))
def entries_today(member: AppMember, session: SessionDep):
    """S03, S04, S29: a helper's own entries, or the whole shop's for the owner, newest first. "Today" is
    the India day. Saved or undone sales, payments and restocks, and held sales that are pending (with
    `approval_id`), rejected or expired; an approved one is listed once, as its sale (app/today.py)."""
    rows = today.entries(session, shop_id=member.shop_id, user_id=member.user_id, role=member.role)
    return r.EntriesToday(
        entries=[
            r.Entry(
                id=row.id,
                kind=row.kind,
                time=row.time,
                customer=row.customer,
                items=[r.EntryItem(name=name, qty=qty) for name, qty in row.items],
                amount=money_str(row.amount),
                payment=row.payment,
                entered_by=row.entered_by,
                status=row.status,
                approval_id=row.approval_id,
            )
            for row in rows
        ]
    )


@router.get("/summary/today", response_model=r.SummaryToday, responses=errors(**_OWNER))
def summary_today(owner: Owner, session: SessionDep):
    """S04 tiles, owner only, from today's saved entries that aren't undone (gap 5): cash in drawer = cash
    sales + payments, no opening float. Total due counts what customers owe; an advance is not a due."""
    t = today.tiles(session, shop_id=owner.shop_id)
    return r.SummaryToday(
        sales_today=money_str(t.sales_today),
        total_due=money_str(t.total_due),
        customers_with_dues=t.customers_with_dues,
        cash_in_drawer=money_str(t.cash_in_drawer),
        credit_given=money_str(t.credit_given),
        credit_repaid=money_str(t.credit_repaid),
    )


@router.get("/credit", response_model=r.CreditList, responses=errors(**_OWNER))
def credit_list(owner: Owner, session: SessionDep):
    """S26, owner only: everyone who owes something now, largest due first. `received_today` is what they
    paid since midnight India time, not counting undone payments. Totals match the Today tiles: an advance
    is not a due (app/lists.py)."""
    c = lists.credit(session, shop_id=owner.shop_id)
    return r.CreditList(
        total_due=money_str(c.total_due),
        customers_with_dues=c.customers_with_dues,
        over_limit=c.over_limit,
        customers=[
            r.CreditCustomer(
                id=o.id,
                name=o.name,
                due=money_str(o.due),
                limit=money_str(o.limit),
                over_by=_money(o.over_by),
                received_today=_money(o.received_today),
            )
            for o in c.customers
        ],
    )


@router.get("/stock", response_model=r.StockList, responses=errors(**_OWNER))
def stock_list(owner: Owner, session: SessionDep):
    """S27, owner only: every product by name, with what's left (below zero when more was sold than was on
    record) and its status (app/lists.py)."""
    return r.StockList(
        products=[
            r.StockItem(id=p.id, name=p.name, left=p.left, reorder_level=p.reorder_level, status=p.status)
            for p in lists.stock(session, shop_id=owner.shop_id)
        ]
    )


@router.get("/entries/{entry_id}/bill", response_model=r.Bill, responses=errors(**_MEMBER, _404="not_found"))
def bill(entry_id: Id, member: AppMember, session: SessionDep):
    """S23: a saved sale from the caller's shop, any day; a helper opens only their own. A payment,
    restock, held sale, undone sale or another shop's entry is `not_found`. The dues are as they stood when
    the sale was saved, so a bill never changes later (app/bills.py)."""
    try:
        b = bills.bill(
            session, entry_id=entry_id, shop_id=member.shop_id, user_id=member.user_id, role=member.role
        )
    except bills.NotFound:
        raise NOT_FOUND from None
    return r.Bill(
        entry_id=b.entry_id,
        shop_name=b.shop_name,
        customer=b.customer,
        time=b.time,
        entered_by=b.entered_by,
        items=[
            r.BillItem(name=i.name, qty=i.qty, unit_price=money_str(i.unit_price), line_total=money_str(i.line_total))
            for i in b.items
        ],
        total=money_str(b.total),
        payment=b.payment,
        previous_due=_money(b.previous_due),
        this_credit=_money(b.this_credit),
        total_due=_money(b.total_due),
    )


@router.get("/customers/{customer_id}/ledger", response_model=r.CustomerLedger, responses=errors(**_OWNER, _404="not_found"))
def customer_ledger(customer_id: Id, owner: Owner, session: SessionDep):
    """S28, owner only: one customer's statement, oldest first. The opening due (if any), then every saved
    sale (credit or cash), payment and undo; `running_due` is the due after each line, so the last equals
    `due`. A held sale shows only once approved. Another shop's customer is `not_found` (app/statement.py)."""
    try:
        s = statement.statement(session, shop_id=owner.shop_id, customer_id=customer_id)
    except statement.NotFound:
        raise NOT_FOUND from None
    return r.CustomerLedger(
        id=s.id,
        name=s.name,
        due=money_str(s.due),
        limit=money_str(s.limit),
        lines=[
            r.LedgerLine(
                txn_id=l.txn_id,
                time=l.time,
                kind=l.kind,
                amount=money_str(l.amount),
                items=[r.EntryItem(name=name, qty=qty) for name, qty in l.items],
                entered_by=l.entered_by,
                approved_by=l.approved_by,
                running_due=money_str(l.running_due),
            )
            for l in s.lines
        ],
    )


@router.get("/approvals/{approval_id}", response_model=r.ApprovalDetail, responses=errors(**_OWNER, _404="not_found"))
def approval(approval_id: Id, reader: ApprovalReader, session: SessionDep):
    """The owner opens S20 with a Firebase ID token. The worker polls every 2 s with its own token
    and `X-VV-User` (Q1); it sees only the approvals of the helper it acts for. Past 2 minutes a pending
    approval reads as `expired` (R10). Once approved, `saved` holds what contract 1's `saved` event needs
    (gap 1), the same on every poll (app/approvals.py)."""
    try:
        found = approvals.find(
            session, approval_id, shop_id=reader.shop_id, user_id=reader.user_id, via=reader.via
        )
    except approvals.NotFound:
        raise NOT_FOUND from None
    return _detail(approvals.detail(session, found))


def _money(value) -> str | None:
    return money_str(value) if value is not None else None


def _detail(d: approvals.Detail) -> r.ApprovalDetail:
    a = d.approval
    saved = None
    if d.saved is not None:
        saved = r.SavedResult(
            txn_id=d.saved.txn.id,
            total=money_str(d.saved.txn.total),
            payment=d.saved.txn.payment,
            customer_balance=_money(d.saved.customer_balance),
            warnings=[RuleWarning(code=w.code, message=w.message) for w in d.saved.warnings],
        )
    return r.ApprovalDetail(
        id=a.id,
        draft_id=a.draft_id,
        helper=d.helper,
        reason=a.reasons[0],
        reasons=a.reasons,
        held_since=ledger.india_time(a.held_at),
        expires_at=ledger.india_time(a.expires_at),
        customer=d.customer,
        items=[
            r.BillItem(name=l.name, qty=l.qty, unit_price=money_str(l.unit_price), line_total=money_str(l.line_total))
            for l in d.lines
        ],
        total=money_str(a.total),
        payment=a.payment,
        status=a.status,
        limit=_money(d.limit),
        previous_due=_money(d.previous_due),
        this_credit=_money(d.this_credit),
        new_due=_money(d.new_due),
        over_by=_money(d.over_by),
        saved=saved,
    )


@router.post(
    "/approvals/{approval_id}/decision",
    response_model=r.DecisionOut,
    responses=errors(**_OWNER, _404="not_found", _409="already_decided"),
)
def decide(approval_id: Id, body: r.DecisionIn, owner: Owner, session: SessionDep):
    """Owner only, no reason (R11). Approve saves the held sale to the ledger, as held; reject drops it.
    After the 2 minutes the answer is `expired` and nothing is saved. Only the first answer counts: a
    second one (another owner phone, R12) is 409 `already_decided`; read the approval for that answer."""
    try:
        found = approvals.find(session, approval_id, shop_id=owner.shop_id, user_id=owner.user_id, via=owner.via)
        status = approvals.decide(session, found, owner_id=owner.user_id, approve=body.decision == "approve")
    except approvals.NotFound:
        raise NOT_FOUND from None
    except approvals.AlreadyDecided:
        raise ALREADY_DECIDED from None
    return r.DecisionOut(status=status)
