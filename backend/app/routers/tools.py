"""Tool endpoints the agent worker calls (contract 2, owner: Khushbu).

The request and answer models live in app/schemas/tools.py; FastAPI publishes them at /openapi.json,
and that spec is contract 2. Every route answers 501 `not_built` until its PR lands.
"""
from fastapi import APIRouter

from app.deps import VVUser, WorkerToken
from app.routers._stub import errors, not_built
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


@router.post("/lookup_customer", response_model=t.LookupCustomerOut, responses=errors(**_WORKER))
async def lookup_customer(body: t.LookupCustomerIn, user: VVUser, token: WorkerToken):
    """Customers whose name or alias (Latin, Devanagari, Tamil, Telugu) is close to the spoken name."""
    raise not_built()


@router.post("/lookup_product", response_model=t.LookupProductOut, responses=errors(**_WORKER))
async def lookup_product(body: t.LookupProductIn, user: VVUser, token: WorkerToken):
    """Products for each spoken name, with list price and stock left."""
    raise not_built()


@router.post("/add_customer", response_model=t.CustomerOut, responses=errors(**_WORKER))
async def add_customer(body: t.AddCustomerIn, user: VVUser, token: WorkerToken):
    """Adds a customer the agent couldn't find (R17), with the shop's default credit limit.
    A helper's credit sale to them is then held as `unknown_customer` (contract 4)."""
    raise not_built()


@router.post(
    "/calculate_total",
    response_model=t.CalculateTotalOut,
    responses=errors(**_WORKER, _404="unknown_product"),
)
async def calculate_total(body: t.CalculateTotalIn, user: VVUser, token: WorkerToken):
    """Prices every line and the total, half-up to paise. The model never does this arithmetic."""
    raise not_built()


@router.post(
    "/check_rules",
    response_model=t.CheckRulesOut,
    responses=errors(**_WORKER, _404="unknown_customer | unknown_product", _422="credit_needs_customer"),
)
async def check_rules(body: t.CheckRulesIn, user: VVUser, token: WorkerToken):
    """What would happen if this sale were saved now: held for the owner, or saved with warnings."""
    raise not_built()


@router.post(
    "/commit",
    response_model=t.CommitOut,
    responses=errors(
        **_WORKER,
        _404="unknown_customer | unknown_product",
        _409="confirm_duplicate",
        _422="credit_needs_customer",
    ),
)
async def commit(body: t.CommitIn, user: VVUser, token: WorkerToken):
    """Re-prices and re-checks on the server, then saves the sale, or holds it for the owner and
    sends the push (contract 4). 409 `confirm_duplicate`: ask the caller, then send again with
    `confirm_duplicate: true`. Once held, the worker only polls GET /approvals/{id}; it never commits again."""
    raise not_built()


@router.post(
    "/record_payment",
    response_model=t.RecordPaymentOut,
    responses=errors(**_WORKER, _404="unknown_customer"),
)
async def record_payment(body: t.RecordPaymentIn, user: VVUser, token: WorkerToken):
    """A customer paying back credit. Either role; never held (Q8)."""
    raise not_built()


@router.post("/restock", response_model=t.RestockOut, responses=errors(**_WORKER, _404="unknown_product"))
async def restock(body: t.RestockIn, user: VVUser, token: WorkerToken):
    """Goods received. Either role; never held (Q8)."""
    raise not_built()


@router.post("/undo_last", response_model=t.UndoLastOut, responses=errors(**_WORKER, _404="nothing_to_undo"))
async def undo_last(body: t.UndoLastIn, user: VVUser, token: WorkerToken):
    """Writes a reversal of the caller's own latest saved entry from today (D3, Q7)."""
    raise not_built()


@router.post("/show_bill", response_model=t.ShowBillOut, responses=errors(**_WORKER, _404="not_found"))
async def show_bill(body: t.ShowBillIn, user: VVUser, token: WorkerToken):
    """What the agent says when asked for the bill."""
    raise not_built()
