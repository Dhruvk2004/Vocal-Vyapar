"""In-memory transaction draft owned by one agent session.

The draft is deliberately a data container.  It never calculates money: unit
prices, line totals, totals, due, and credit limits are copied as decimal
strings returned by Ledger API tools.
"""
from __future__ import annotations

from copy import deepcopy
from dataclasses import dataclass, field
from typing import Any, Literal, Protocol
import uuid


Intent = Literal["sale", "payment", "restock"]
Payment = Literal["cash", "credit"]
DraftStatus = Literal["filling", "ready_for_readback", "awaiting_approval", "saved", "discarded"]


@dataclass(slots=True)
class DraftState:
    """The complete bill-card state sent to the app after each change.

    A ``DraftState`` belongs to one worker session and remains in memory only.
    Its dictionaries use the exact field names from contract 1 so its snapshot
    can be passed directly to ``EventEmitter.draft``.
    """

    draft_id: str
    intent: Intent | None = None
    customer: dict[str, Any] | None = None
    items: list[dict[str, Any]] = field(default_factory=list)
    total: str | None = None
    payment: Payment | None = None
    missing: list[str] = field(default_factory=list)
    status: DraftStatus = "filling"

    def snapshot(self) -> dict[str, Any]:
        """Return an isolated full contract-1 draft snapshot.

        Deep-copying prevents a later in-memory edit from changing data that is
        already queued for the app over a LiveKit data message.
        """
        return deepcopy(
            {
                "draft_id": self.draft_id,
                "intent": self.intent,
                "customer": self.customer,
                "items": self.items,
                "total": self.total,
                "payment": self.payment,
                "missing": self.missing,
                "status": self.status,
            }
        )


class DraftEventSink(Protocol):
    """The one EventEmitter method needed to keep the app's bill card in sync."""

    async def draft(self, snapshot: dict[str, Any] | None) -> dict[str, Any]: ...


class DraftUpdater:
    """Replaces the local draft and publishes its complete snapshot.

    The agent calls this through its ``update_draft`` function tool.  Updates
    are full replacements, not patches: Gemini must provide every draft field
    it currently knows, including ``None`` for an unknown value.  This makes
    the worker's state and the app's replacement-only bill card agree.
    """

    def __init__(self, draft: DraftState, events: DraftEventSink) -> None:
        self.draft = draft
        self._events = events

    async def replace(
        self,
        *,
        intent: Intent | None,
        customer: dict[str, Any] | None,
        items: list[dict[str, Any]],
        total: str | None,
        payment: Payment | None,
        missing: list[str],
        status: DraftStatus,
    ) -> dict[str, Any]:
        """Store a complete snapshot and publish it as a contract-1 event."""
        self.draft.intent = intent
        self.draft.customer = deepcopy(customer)
        self.draft.items = deepcopy(items)
        self.draft.total = total
        self.draft.payment = payment
        self.draft.missing = list(missing)
        self.draft.status = status

        snapshot = self.draft.snapshot()
        await self._events.draft(snapshot)
        return snapshot

    async def update(self, **changes: Any) -> dict[str, Any]:
        """Change only the given fields, then publish the complete snapshot.

        The worker calls this with values copied from Ledger API tool results,
        so the app's bill card fills in while the shopkeeper is still talking
        instead of waiting for Gemini to call ``update_draft``.
        """
        unknown = set(changes) - {"intent", "customer", "items", "total", "payment", "missing", "status"}
        if unknown:
            raise ValueError(f"unknown draft fields: {sorted(unknown)}")
        current = self.draft
        return await self.replace(
            intent=changes.get("intent", current.intent),
            customer=changes.get("customer", current.customer),
            items=changes.get("items", current.items),
            total=changes.get("total", current.total),
            payment=changes.get("payment", current.payment),
            missing=changes.get("missing", current.missing),
            status=changes.get("status", current.status),
        )

    async def clear(self) -> None:
        """Clear the worker draft and the app bill card after a terminal action."""
        await self._events.draft(None)
        self.draft = DraftState(draft_id=f"d-{uuid.uuid4().hex[:8]}")
