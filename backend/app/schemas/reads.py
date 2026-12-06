"""What the app's screens read (contract 2 read endpoints, A → C, 2 Dec) and the owner's side of the
approval loop (contract 4). Always the caller's own shop, from the membership. Money is a decimal
string; the app shows it as sent and adds nothing up (rule 3). "Today" is the India day
(Asia/Kolkata), whatever the server's clock (gap 4).
"""
from typing import Literal

from pydantic import AwareDatetime, ConfigDict, Field

from app.schemas.common import HoldReason, Money, Payment, Qty, RuleWarning, Stock, Strict

EntryKind = Literal["sale", "payment", "restock"]
EntryStatus = Literal["saved", "pending", "rejected", "expired", "undone"]
ApprovalStatus = Literal["pending", "approved", "rejected", "expired"]

FALLBACK_NAME = (
    'Name of {who}. Never empty: "Owner" or "Helper" (by role) while that person has no name yet (PUT /me).'
)


class EntryItem(Strict):
    name: str
    qty: Qty


class Entry(Strict):
    """One row of S03 / S04 / S29."""

    id: str = Field(description="The entry's txn id, or the approval id while it is pending, rejected or expired.")
    kind: EntryKind
    time: AwareDatetime
    customer: str | None = Field(default=None, description="Null for a walk-in sale or a restock.")
    items: list[EntryItem] = Field(description="Empty for a payment.")
    amount: Money = Field(description='Sale total or payment received; "0.00" for a restock.')
    payment: Payment | None = Field(description='Cash or credit for a sale, "cash" for a payment, null for a restock.')
    entered_by: str = Field(description=FALLBACK_NAME.format(who="whoever spoke it"))
    status: EntryStatus
    approval_id: str | None = Field(default=None, description="Set while pending, so the owner can open it.")


class EntriesToday(Strict):
    entries: list[Entry] = Field(description="Newest first. A helper gets their own; the owner the whole shop.")


class SummaryToday(Strict):
    """S04, owner only. The last three tiles follow gap 5 and are for Dhruv to confirm."""

    sales_today: Money = Field(description="Saved sales today, cash and credit.")
    total_due: Money = Field(description="Everything customers owe now.")
    customers_with_dues: int
    cash_in_drawer: Money = Field(description="Cash sales today plus payments received today. No opening float.")
    credit_given: Money = Field(description="Credit sales saved today.")
    credit_repaid: Money = Field(description="Payments received today.")


class CreditCustomer(Strict):
    id: str
    name: str
    due: Money
    limit: Money
    over_by: Money | None = Field(default=None, description="Set only when the due is over the limit.")
    received_today: Money | None = Field(default=None, description="Set only when they paid something today.")


class CreditList(Strict):
    """S26, owner only."""

    total_due: Money
    customers_with_dues: int
    over_limit: int = Field(description="How many customers are over their limit.")
    customers: list[CreditCustomer] = Field(description="Everyone who owes something, largest due first.")


class StockItem(Strict):
    id: str
    name: str
    left: Stock
    reorder_level: int
    status: Literal["ok", "low", "out"] = Field(description="out: 0 or less. low: at or below the reorder level.")


class StockList(Strict):
    """S27, owner only."""

    products: list[StockItem]


class BillItem(Strict):
    name: str
    qty: Qty
    unit_price: Money
    line_total: Money


class Bill(Strict):
    """S23: one saved sale as the customer sees it."""

    entry_id: str
    shop_name: str
    customer: str | None = Field(default=None, description="Null for a walk-in cash sale.")
    time: AwareDatetime
    entered_by: str = Field(description=FALLBACK_NAME.format(who="whoever spoke it"))
    items: list[BillItem]
    total: Money
    payment: Payment
    previous_due: Money | None = Field(default=None, description="What the customer owed before this sale.")
    this_credit: Money | None = Field(default=None, description="Set on a credit sale.")
    total_due: Money | None = Field(default=None, description="What the customer owes after this sale.")


class SavedResult(Strict):
    """Contract 1's `saved` event data without `draft_id`, for the worker once approved (gap 1)."""

    txn_id: str
    total: Money
    payment: Payment
    customer_balance: Money | None = None
    warnings: list[RuleWarning]


class ApprovalDetail(Strict):
    """S20 for the owner; the worker polls the same route every 2 s for `status` (contract 4)."""

    id: str
    draft_id: str
    helper: str = Field(description=FALLBACK_NAME.format(who="the helper who asked"))
    reason: HoldReason
    reasons: list[HoldReason]
    held_since: AwareDatetime
    expires_at: AwareDatetime = Field(description="held_since + 2 minutes (R10).")
    customer: str | None = Field(default=None, description="Null only for a walk-in sale held for an unusual rate.")
    items: list[BillItem]
    total: Money
    payment: Payment
    status: ApprovalStatus
    limit: Money | None = None
    previous_due: Money | None = None
    this_credit: Money | None = None
    new_due: Money | None = None
    over_by: Money | None = None
    saved: SavedResult | None = Field(default=None, description="Set once approved: the ledger entry it became.")


class DecisionIn(Strict):
    model_config = ConfigDict(json_schema_extra={"examples": [{"decision": "approve"}]})

    decision: Literal["approve", "reject"]


class DecisionOut(Strict):
    status: Literal["approved", "rejected", "expired"] = Field(
        description="expired when the 2 minutes ran out before the decision arrived.",
    )


class LedgerLine(Strict):
    txn_id: str
    time: AwareDatetime
    kind: Literal["opening", "sale", "payment", "undo"] = Field(
        description="opening: the due the shop started with (first line, when there was one). undo: a reversal."
    )
    amount: Money = Field(description="Never negative. For opening, that customer's opening due.")
    items: list[EntryItem]
    entered_by: str = Field(description=FALLBACK_NAME.format(who="whoever spoke it"))
    approved_by: str | None = None
    running_due: Money


class CustomerLedger(Strict):
    """S28, owner only, optional: built last, dropped first."""

    id: str
    name: str
    due: Money
    limit: Money
    lines: list[LedgerLine] = Field(description="Oldest first, so running_due reads down the page.")
