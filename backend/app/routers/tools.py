"""Tool endpoints the agent worker calls (contract 2, owner: Khushbu).

The request and answer models live in app/schemas/tools.py; FastAPI publishes them at /openapi.json,
and that spec is contract 2. All 10 tools are built (P3).
"""
from fastapi import APIRouter, BackgroundTasks, HTTPException
from sqlalchemy import select

from app import customers, ledger, pricing, push, rules
from app.deps import SessionDep, WorkerMember
from app.lookup import best_matches
from app.models import Customer, CustomerAlias, Product, ProductAlias, customer_dues, product_stock
from app.money import money_str, to_money
from app.routers._stub import errors
from app.schemas import tools as t

router = APIRouter(prefix="/tools", tags=["tools"])

TOOL_NAMES = (
    "lookup_customer",
    "lookup_product",
    "add_customer",
    "calculate_total",
    "check_rules",
    "commit",
    "record_payment",
    "restock",
    "undo_last",
    "show_bill",
)

_WORKER = {"_401": "unauthenticated", "_403": "not_member"}
UNKNOWN_PRODUCT = HTTPException(status_code=404, detail="unknown_product")
UNKNOWN_CUSTOMER = HTTPException(status_code=404, detail="unknown_customer")
CREDIT_NEEDS_CUSTOMER = HTTPException(status_code=422, detail="credit_needs_customer")
CONFIRM_DUPLICATE = HTTPException(status_code=409, detail="confirm_duplicate")
DRAFT_ID_USED = HTTPException(status_code=409, detail="draft_id_used")
AMOUNT_NOT_POSITIVE = HTTPException(status_code=422, detail="amount_not_positive")
NOTHING_TO_UNDO = HTTPException(status_code=404, detail="nothing_to_undo")
APPROVAL_PENDING = HTTPException(status_code=409, detail="approval_pending")
NOT_FOUND = HTTPException(status_code=404, detail="not_found")


def _priced(session, shop_id: str, items) -> pricing.Priced:
    try:
        return pricing.price(session, shop_id, items)
    except pricing.UnknownProduct:
        raise UNKNOWN_PRODUCT from None


def _priced_items(priced: pricing.Priced) -> list[t.PricedItem]:
    return [
        t.PricedItem(
            product_id=line.product_id,
            name=line.name,
            qty=line.qty,
            unit_price=money_str(line.unit_price),
            line_total=money_str(line.line_total),
        )
        for line in priced.lines
    ]


@router.post("/lookup_customer", response_model=t.LookupCustomerOut, responses=errors(**_WORKER))
def lookup_customer(body: t.LookupCustomerIn, member: WorkerMember, session: SessionDep):
    """Customers whose name or alias (Latin, Devanagari, Tamil, Telugu) is close to the spoken name.

    Up to 3, best first, only from the caller's shop. `confident` is true for one clear match; otherwise
    the agent asks between them (app/lookup.py). Empty when nobody is close: the agent may offer
    add_customer (R17).
    """
    aliases = session.execute(
        select(CustomerAlias.customer_id, CustomerAlias.alias).where(CustomerAlias.shop_id == member.shop_id)
    ).all()
    hits = best_matches(body.name, aliases)
    if not hits:
        return t.LookupCustomerOut(matches=[])
    rows = {
        c.id: (c, due)
        for c, due in session.execute(
            select(Customer, customer_dues.c.due)
            .join(customer_dues, customer_dues.c.customer_id == Customer.id)
            .where(Customer.id.in_([h.id for h in hits]), Customer.shop_id == member.shop_id)
        ).all()
    }
    return t.LookupCustomerOut(
        matches=[
            t.CustomerMatch(
                id=h.id,
                name=rows[h.id][0].name,
                due=money_str(rows[h.id][1]),
                credit_limit=money_str(rows[h.id][0].credit_limit),
                confident=h.confident,
            )
            for h in hits
        ]
    )


@router.post("/lookup_product", response_model=t.LookupProductOut, responses=errors(**_WORKER))
def lookup_product(body: t.LookupProductIn, member: WorkerMember, session: SessionDep):
    """Products for each spoken name, with list price and stock left: one result per name, in order."""
    aliases = session.execute(
        select(ProductAlias.product_id, ProductAlias.alias).where(ProductAlias.shop_id == member.shop_id)
    ).all()
    found = [best_matches(name, aliases) for name in body.names]
    ids = {h.id for hits in found for h in hits}
    rows = {
        p.id: (p, stock)
        for p, stock in session.execute(
            select(Product, product_stock.c.stock)
            .join(product_stock, product_stock.c.product_id == Product.id)
            .where(Product.id.in_(ids), Product.shop_id == member.shop_id)
        ).all()
    } if ids else {}
    return t.LookupProductOut(
        results=[
            t.ProductResult(
                query=name,
                matches=[
                    t.ProductMatch(
                        product_id=h.id,
                        name=rows[h.id][0].name,
                        unit_price=money_str(rows[h.id][0].unit_price),
                        stock_left=rows[h.id][1],
                        confident=h.confident,
                    )
                    for h in hits
                ],
            )
            for name, hits in zip(body.names, found, strict=True)
        ]
    )


@router.post("/add_customer", response_model=t.CustomerOut, responses=errors(**_WORKER))
def add_customer(body: t.AddCustomerIn, member: WorkerMember, session: SessionDep):
    """Adds a customer the agent couldn't find (R17), with the shop's default credit limit.
    A helper's credit sale to them is then held as `unknown_customer` (contract 4).

    A name that is already this shop's customer returns that customer with `is_new: false`, so a repeat
    call never makes a second one.
    """
    added = customers.add_customer(session, member.shop_id, body.name, member.user_id)
    return t.CustomerOut(
        id=added.customer.id,
        name=added.customer.name,
        due=money_str(added.due),
        credit_limit=money_str(added.customer.credit_limit),
        is_new=added.is_new,
    )


@router.post(
    "/calculate_total",
    response_model=t.CalculateTotalOut,
    responses=errors(**_WORKER, _404="unknown_product"),
)
def calculate_total(body: t.CalculateTotalIn, member: WorkerMember, session: SessionDep):
    """Prices every line and the total, half-up to paise. The model never does this arithmetic.

    List prices come from the shop's products; a spoken `unit_price` replaces it for that line (Q5).
    Lines keep the order they came in. Saves nothing.
    """
    priced = _priced(session, member.shop_id, body.items)
    return t.CalculateTotalOut(items=_priced_items(priced), total=money_str(priced.total))


@router.post(
    "/check_rules",
    response_model=t.CheckRulesOut,
    responses=errors(**_WORKER, _404="unknown_customer | unknown_product", _422="credit_needs_customer"),
)
def check_rules(body: t.CheckRulesIn, member: WorkerMember, session: SessionDep):
    """What would happen if this sale were saved now: held for the owner, or saved with warnings.

    The rules are in app/rules.py. A helper's rule break holds the sale (`needs_approval`, `reasons`); the
    owner's comes back as a warning (Q9). Every number the agent says is here: total, due after, limit,
    over by. Saves nothing.
    """
    try:
        verdict = rules.evaluate(
            session,
            shop_id=member.shop_id,
            role=member.role,
            customer_id=body.customer_id,
            items=body.items,
            payment=body.payment,
        )
    except pricing.UnknownProduct:
        raise UNKNOWN_PRODUCT from None
    except rules.UnknownCustomer:
        raise UNKNOWN_CUSTOMER from None
    except rules.CreditNeedsCustomer:
        raise CREDIT_NEEDS_CUSTOMER from None
    return t.CheckRulesOut(
        needs_approval=verdict.needs_approval,
        reasons=verdict.reasons,
        warnings=[t.RuleWarning(code=w.code, message=w.message) for w in verdict.warnings],
        total=money_str(verdict.total),
        due_after=money_str(verdict.due_after) if verdict.due_after is not None else None,
        credit_limit=money_str(verdict.credit_limit) if verdict.credit_limit is not None else None,
        over_by=money_str(verdict.over_by) if verdict.over_by is not None else None,
    )


@router.post(
    "/commit",
    response_model=t.CommitOut,
    responses=errors(
        **_WORKER,
        _404="unknown_customer | unknown_product",
        _409="confirm_duplicate | draft_id_used",
        _422="credit_needs_customer",
    ),
)
def commit(body: t.CommitIn, member: WorkerMember, session: SessionDep, background: BackgroundTasks):
    """Re-prices and re-checks on the server, then saves the sale, or holds it for the owner and
    sends the push (contract 4). 409 `confirm_duplicate`: ask the caller, then send again with
    `confirm_duplicate: true`. Once held, the worker only polls GET /approvals/{id}; it never commits again.

    The same `draft_id` again returns the first answer and saves nothing new (app/ledger.py); a `draft_id`
    already used by a payment or restock is 409 `draft_id_used`.
    """
    try:
        result = ledger.commit_sale(
            session,
            shop_id=member.shop_id,
            user_id=member.user_id,
            role=member.role,
            draft_id=body.draft_id,
            customer_id=body.customer_id,
            items=body.items,
            payment=body.payment,
            confirm_duplicate=body.confirm_duplicate,
        )
    except pricing.UnknownProduct:
        raise UNKNOWN_PRODUCT from None
    except rules.UnknownCustomer:
        raise UNKNOWN_CUSTOMER from None
    except rules.CreditNeedsCustomer:
        raise CREDIT_NEEDS_CUSTOMER from None
    except ledger.ConfirmDuplicate:
        raise CONFIRM_DUPLICATE from None
    except ledger.DraftUsed:
        raise DRAFT_ID_USED from None
    if isinstance(result, ledger.HeldSale):
        approval = result.approval
        if result.new:  # sent after this answer goes back (app/push.py)
            planned = push.plan(session, approval)
            if planned is not None:
                background.add_task(push.deliver, planned, session.get_bind())
        return t.Pending(
            approval_id=approval.id, reason=approval.reasons[0], reasons=approval.reasons,
            expires_at=ledger.india_time(approval.expires_at),
        )
    return t.Saved(
        txn_id=result.txn.id,
        total=money_str(result.txn.total),
        payment=result.txn.payment,
        customer_balance=money_str(result.customer_balance) if result.customer_balance is not None else None,
        warnings=[t.RuleWarning(code=w.code, message=w.message) for w in result.warnings],
    )


@router.post(
    "/record_payment",
    response_model=t.RecordPaymentOut,
    responses=errors(**_WORKER, _404="unknown_customer", _409="draft_id_used", _422="amount_not_positive"),
)
def record_payment(body: t.RecordPaymentIn, member: WorkerMember, session: SessionDep):
    """A customer paying back credit, in cash. Either role; never held (Q8).

    More than the due is kept as an advance: `customer_balance` goes below zero and an `advance` warning
    says how much (Q6). The same `draft_id` again returns the first answer and saves nothing new.
    """
    try:
        saved = ledger.record_payment(
            session,
            shop_id=member.shop_id,
            user_id=member.user_id,
            draft_id=body.draft_id,
            customer_id=body.customer_id,
            amount=to_money(body.amount),
        )
    except ledger.AmountNotPositive:
        raise AMOUNT_NOT_POSITIVE from None
    except rules.UnknownCustomer:
        raise UNKNOWN_CUSTOMER from None
    except ledger.DraftUsed:
        raise DRAFT_ID_USED from None
    return t.RecordPaymentOut(
        txn_id=saved.txn.id,
        amount=money_str(saved.txn.total),
        customer_balance=money_str(saved.customer_balance),
        warnings=[t.RuleWarning(code=w.code, message=w.message) for w in saved.warnings],
    )


@router.post(
    "/restock",
    response_model=t.RestockOut,
    responses=errors(**_WORKER, _404="unknown_product", _409="draft_id_used"),
)
def restock(body: t.RestockIn, member: WorkerMember, session: SessionDep):
    """Goods received. Either role; never held (Q8).

    Items keep the order they came in; `stock_left` is each product's stock after the whole restock. The
    same `draft_id` again returns the first answer and adds nothing.
    """
    try:
        saved = ledger.restock(
            session, shop_id=member.shop_id, user_id=member.user_id, draft_id=body.draft_id, items=body.items
        )
    except pricing.UnknownProduct:
        raise UNKNOWN_PRODUCT from None
    except ledger.DraftUsed:
        raise DRAFT_ID_USED from None
    return t.RestockOut(
        txn_id=saved.txn.id,
        items=[
            t.RestockedItem(product_id=i.product_id, name=i.name, qty=i.qty, stock_left=i.stock_left)
            for i in saved.items
        ],
    )


@router.post(
    "/undo_last",
    response_model=t.UndoLastOut,
    responses=errors(**_WORKER, _404="nothing_to_undo", _409="approval_pending"),
)
def undo_last(body: t.UndoLastIn, member: WorkerMember, session: SessionDep):
    """Writes a reversal of the caller's own latest entry from today, India time (D3, R26): a sale, payment
    or restock. Nothing is deleted; stock and dues go back to what they were.

    Sent again it returns the same undo and reverses nothing more, so a retry is safe; an older entry is never
    undone. 409 `approval_pending`: the caller's latest sale is still waiting for the owner. 404
    `nothing_to_undo`: nothing of the caller's today, or their latest sale was rejected or expired.
    """
    try:
        undone = ledger.undo_last(session, shop_id=member.shop_id, user_id=member.user_id)
    except ledger.NothingToUndo:
        raise NOTHING_TO_UNDO from None
    except ledger.ApprovalPending:
        raise APPROVAL_PENDING from None
    return t.UndoLastOut(
        txn_id=undone.original.id,
        reversal_txn_id=undone.reversal.id,
        kind=undone.original.kind,
        total=money_str(undone.original.total),
    )


@router.post("/show_bill", response_model=t.ShowBillOut, responses=errors(**_WORKER, _404="not_found"))
def show_bill(body: t.ShowBillIn, member: WorkerMember, session: SessionDep):
    """What the agent says when asked for the bill: the sale `txn_id` from the caller's shop, or else the
    caller's latest sale today, with the customer's due now. An undone sale, a payment or a restock is 404
    `not_found`. Saves nothing.
    """
    found = ledger.latest_bill(session, shop_id=member.shop_id, user_id=member.user_id, txn_id=body.txn_id)
    if found is None:
        raise NOT_FOUND
    return t.ShowBillOut(
        txn_id=found.txn.id,
        total=money_str(found.txn.total),
        payment=found.txn.payment,
        customer=found.customer,
        total_due=money_str(found.total_due) if found.total_due is not None else None,
    )
