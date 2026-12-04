"""Requests and answers for `POST /tools/<name>` (contract 2, owner: Khushbu).

Only the agent worker calls these (Q1): `Authorization: Bearer <Google ID token of the VM's service
account>` plus `X-VV-User: <Firebase uid of the person in the room>`. The shop and role always come
from that user's membership, never from the request.

The tools keep no draft (D17, Q2): every call carries everything it needs. `draft_id` is only an
idempotency key on the calls that save something, so a retry after a barge-in can't save twice.
Prices, totals, dues and limits always come from these answers; the worker copies them, never works
them out. Item and customer fields match contract 1's draft, so the worker can copy them across.
"""
from typing import Annotated, Literal

from pydantic import AwareDatetime, ConfigDict, Field

from app.schemas.common import (
    AmountIn,
    HoldReason,
    Money,
    Payment,
    Qty,
    RuleWarning,
    Stock,
    Strict,
)

Name = Annotated[str, Field(min_length=1, max_length=80, description="As spoken, any script.")]
Id = Annotated[str, Field(min_length=1, max_length=64)]
DraftId = Annotated[
    str,
    Field(
        min_length=1,
        max_length=64,
        description="The worker's draft id. Sending the same one again returns the first answer and saves nothing new.",
    ),
]


# ---- lookups ---------------------------------------------------------------------------------


class LookupCustomerIn(Strict):
    model_config = ConfigDict(json_schema_extra={"examples": [{"name": "Meena didi"}]})

    name: Name


class CustomerMatch(Strict):
    id: str
    name: str
    due: Money = Field(description="What the customer owes now, before this sale.")
    credit_limit: Money
    confident: bool = Field(
        description="True for one clear match. False when two names are close: the agent asks which one.",
    )


class LookupCustomerOut(Strict):
    matches: list[CustomerMatch] = Field(max_length=3, description="Best first; empty when nobody is close.")


class LookupProductIn(Strict):
    model_config = ConfigDict(json_schema_extra={"examples": [{"names": ["water bottle", "Parle-G"]}]})

    names: list[Name] = Field(min_length=1, max_length=10)


class ProductMatch(Strict):
    product_id: str
    name: str
    unit_price: Money = Field(description="List price.")
    stock_left: Stock
    confident: bool


class ProductResult(Strict):
    query: str = Field(description="The name as sent.")
    matches: list[ProductMatch] = Field(max_length=3)


class LookupProductOut(Strict):
    results: list[ProductResult] = Field(description="One per name sent, in the same order.")


class AddCustomerIn(Strict):
    model_config = ConfigDict(json_schema_extra={"examples": [{"name": "Raju"}]})

    name: Name


class CustomerOut(Strict):
    """The same shape as contract 1's draft `customer`."""

    id: str
    name: str
    due: Money
    credit_limit: Money = Field(description="The shop's default limit for a new customer.")
    is_new: bool = Field(description="True when this call created the customer (R17).")


# ---- pricing and rules -----------------------------------------------------------------------


class ItemIn(Strict):
    product_id: Id
    qty: Qty
    unit_price: AmountIn | None = Field(
        default=None,
        description="Only when someone spoke a different price. More than 25% from the list price is an unusual rate (Q5).",
    )


class PricedItem(Strict):
    """The same shape as contract 1's draft item."""

    product_id: str
    name: str
    qty: Qty
    unit_price: Money
    line_total: Money


_SALE_EXAMPLE = {
    "customer_id": "c-meena",
    "items": [{"product_id": "p-water-1l", "qty": 2}, {"product_id": "p-parleg", "qty": 5}],
    "payment": "credit",
}


class CalculateTotalIn(Strict):
    model_config = ConfigDict(json_schema_extra={"examples": [{"items": _SALE_EXAMPLE["items"]}]})

    items: list[ItemIn] = Field(min_length=1, max_length=30)


class CalculateTotalOut(Strict):
    items: list[PricedItem]
    total: Money


class CheckRulesIn(Strict):
    """A sale only: payments and restocks are never held (Q8)."""

    model_config = ConfigDict(json_schema_extra={"examples": [_SALE_EXAMPLE]})

    customer_id: Id | None = Field(default=None, description="Null for a walk-in cash sale.")
    items: list[ItemIn] = Field(min_length=1, max_length=30)
    payment: Payment


class CheckRulesOut(Strict):
    needs_approval: bool = Field(description="True only for a helper's rule break (contract 4).")
    reasons: list[HoldReason] = Field(description="Why it would be held; empty when it saves straight away.")
    warnings: list[RuleWarning] = Field(description="To say out loud before the read-back.")
    total: Money
    due_after: Money | None = Field(default=None, description="The customer's due if this sale saves (credit sales).")
    credit_limit: Money | None = None
    over_by: Money | None = Field(default=None, description="How far over the limit; set only when over.")


# ---- saving ----------------------------------------------------------------------------------


class CommitIn(Strict):
    model_config = ConfigDict(json_schema_extra={"examples": [{"draft_id": "d-0002", **_SALE_EXAMPLE}]})

    draft_id: DraftId
    customer_id: Id | None = Field(default=None, description="Null for a walk-in cash sale.")
    items: list[ItemIn] = Field(min_length=1, max_length=30)
    payment: Payment
    confirm_duplicate: bool = Field(
        default=False,
        description="Set after the caller confirms a sale check_rules called a likely duplicate (Q4).",
    )


class Saved(Strict):
    """Everything contract 1's `saved` event needs except `draft_id`."""

    status: Literal["saved"] = "saved"
    txn_id: str
    total: Money
    payment: Payment
    customer_balance: Money | None = Field(default=None, description="The customer's due after this sale.")
    warnings: list[RuleWarning]


class Pending(Strict):
    """Held for the owner (contract 4). Nothing is in the ledger until the owner approves."""

    status: Literal["pending"] = "pending"
    approval_id: str
    reason: HoldReason = Field(description="The first reason, as contract 1's `approval` event carries.")
    reasons: list[HoldReason]
    expires_at: AwareDatetime = Field(description="2 minutes after the hold (R10).")


CommitOut = Annotated[Saved | Pending, Field(discriminator="status")]


class RecordPaymentIn(Strict):
    model_config = ConfigDict(
        json_schema_extra={"examples": [{"draft_id": "d-0003", "customer_id": "c-khan", "amount": "100.00"}]}
    )

    draft_id: DraftId
    customer_id: Id
    amount: AmountIn = Field(description="Received in cash. More than the due is kept as an advance (Q6).")


class RecordPaymentOut(Strict):
    txn_id: str
    amount: Money
    customer_balance: Money = Field(description="The due after the payment; below zero is an advance.")
    warnings: list[RuleWarning]


class RestockItemIn(Strict):
    product_id: Id
    qty: Qty


class RestockIn(Strict):
    model_config = ConfigDict(
        json_schema_extra={"examples": [{"draft_id": "d-0004", "items": [{"product_id": "p-parleg", "qty": 24}]}]}
    )

    draft_id: DraftId
    items: list[RestockItemIn] = Field(min_length=1, max_length=30)


class RestockedItem(Strict):
    product_id: str
    name: str
    qty: Qty
    stock_left: Stock


class RestockOut(Strict):
    txn_id: str
    items: list[RestockedItem]


class UndoLastIn(Strict):
    """Undoes the caller's own latest entry from today, India time (R26). Sent again, it returns the same
    undo: an older entry is never undone."""

    model_config = ConfigDict(json_schema_extra={"examples": [{}]})


class UndoLastOut(Strict):
    txn_id: str = Field(description="The entry that was undone, as contract 1's `undone` event carries.")
    reversal_txn_id: str = Field(description="The reversal entry written to the ledger (D3).")
    kind: Literal["sale", "payment", "restock"]
    total: Money


class ShowBillIn(Strict):
    model_config = ConfigDict(json_schema_extra={"examples": [{}]})

    txn_id: Id | None = Field(
        default=None, description="A sale from the caller's shop. Defaults to the caller's latest sale today; never an undone one."
    )


class ShowBillOut(Strict):
    """Only what the agent says out loud; the app opens bills from its own list (gap 9)."""

    txn_id: str
    total: Money
    payment: Payment
    customer: str | None = None
    total_due: Money | None = Field(default=None, description="The customer's due now.")
