"""Read endpoints for the app's screens (contract 2, A → C) and the approval loop (contract 4)."""
from typing import Annotated

from fastapi import APIRouter, Path

from app.deps import AppCaller, VVUserOptional
from app.routers._stub import errors, not_built
from app.schemas import reads as r

router = APIRouter(tags=["reads"])

_MEMBER = {"_401": "unauthenticated", "_403": "not_member"}
_OWNER = {"_401": "unauthenticated", "_403": "not_member | owner_only"}

Id = Annotated[str, Path(min_length=1, max_length=64)]


@router.get("/entries/today", response_model=r.EntriesToday, responses=errors(**_MEMBER))
async def entries_today(caller: AppCaller):
    """S03, S04, S29: a helper's own entries, or the whole shop's for the owner."""
    raise not_built()


@router.get("/summary/today", response_model=r.SummaryToday, responses=errors(**_OWNER))
async def summary_today(caller: AppCaller):
    """S04 tiles, owner only."""
    raise not_built()


@router.get("/credit", response_model=r.CreditList, responses=errors(**_OWNER))
async def credit_list(caller: AppCaller):
    """S26, owner only."""
    raise not_built()


@router.get("/stock", response_model=r.StockList, responses=errors(**_OWNER))
async def stock_list(caller: AppCaller):
    """S27, owner only."""
    raise not_built()


@router.get("/entries/{entry_id}/bill", response_model=r.Bill, responses=errors(**_MEMBER, _404="not_found"))
async def bill(entry_id: Id, caller: AppCaller):
    """S23. A helper sees only their own sales. A payment, restock, held sale or another shop's
    entry is `not_found`."""
    raise not_built()


@router.get("/customers/{customer_id}/ledger", response_model=r.CustomerLedger, responses=errors(**_OWNER, _404="not_found"))
async def customer_ledger(customer_id: Id, caller: AppCaller):
    """S28, optional: built last, dropped first."""
    raise not_built()


@router.get("/approvals/{approval_id}", response_model=r.ApprovalDetail, responses=errors(**_OWNER, _404="not_found"))
async def approval(approval_id: Id, caller: AppCaller, worker_user: VVUserOptional = None):
    """The owner opens S20 with a Firebase ID token. The worker polls every 2 s with its own token
    and `X-VV-User` (Q1); it sees only the approvals it asked for. Past 2 minutes a pending approval
    reads as `expired` (R10)."""
    raise not_built()


@router.post(
    "/approvals/{approval_id}/decision",
    response_model=r.DecisionOut,
    responses=errors(**_OWNER, _404="not_found", _409="already_decided"),
)
async def decide(approval_id: Id, body: r.DecisionIn, caller: AppCaller):
    """Owner only, no reason (R11). Approve saves the held sale to the ledger; reject drops it."""
    raise not_built()
