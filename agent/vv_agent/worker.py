"""LiveKit agent worker (owner: Niranjan). SKELETON: wires Gemini Live to the room and to contract 1.

Run on a laptop without the app:   python -m vv_agent.worker console
Run against LiveKit Cloud:         python -m vv_agent.worker dev
"""
from __future__ import annotations

import asyncio
import json
import os
import uuid
import time
from typing import Any

from dotenv import load_dotenv
from livekit.agents import Agent, AgentSession, JobContext, ToolError, WorkerOptions, cli, function_tool
from livekit.plugins import google

from vv_agent.approval import wait_for_decision
from vv_agent.draft import DraftState, DraftStatus, DraftUpdater, Intent, Payment
from vv_agent.draft_fill import customer_from_add, customer_from_lookup, items_after_product_lookup, priced_sale
from vv_agent.events import TOPIC, EventEmitter
from vv_agent.ledger import LedgerApiError, LedgerClient
from vv_agent.prompts import LANGUAGE_NAMES, build_instructions
from vv_agent.tool_args import normalize_product_names

load_dotenv()



# Draft statuses only the worker sets, from the Ledger API's commit answer.
WORKER_OWNED_STATUSES = frozenset({"awaiting_approval", "saved", "discarded"})

NEEDS_APPROVAL_NEXT_STEP = (
    "Not on hold yet. Read back the total and ask for a clear yes. On yes, call commit: "
    "commit holds the sale and asks the owner. Do not say it is waiting for the owner before that."
)

class CounterAgent(Agent):
    """The in-room voice agent and its local/ledger function tools."""

    def __init__(
        self,
        *,
        instructions: str,
        language: str,
        drafts: DraftUpdater,
        events: EventEmitter,
        ledger: LedgerClient,
    ) -> None:
        self._drafts = drafts
        self._events = events
        self._ledger = ledger
        self._language = language
        self._pending_approval_id: str | None = None
        self._approval_task: asyncio.Task[None] | None = None
        super().__init__(instructions=instructions)

    async def aclose(self) -> None:
        task = self._approval_task
        try:
            if task is not None:
                if not task.done():
                    task.cancel()
                try:
                    await task
                except asyncio.CancelledError:
                    pass
        finally:
            await self._ledger.aclose()

    async def _call_ledger_tool(self, name: str, args: dict[str, Any], summary: str) -> dict[str, Any]:
        """Run a blocking Ledger API tool and mirror its visible lifecycle to the app."""
        call_id = f"call-{uuid.uuid4().hex[:8]}"
        started_at = time.monotonic()
        await self._events.tool(call_id, name, "started", args=args)
        try:
            result = await self._ledger.post_tool(name, args)
        except asyncio.CancelledError:
            elapsed_ms = round((time.monotonic() - started_at) * 1000)
            await self._events.tool(call_id, name, "cancelled", ms=elapsed_ms)
            raise
        except LedgerApiError as exc:
            elapsed_ms = round((time.monotonic() - started_at) * 1000)
            await self._events.tool(call_id, name, "failed", ms=elapsed_ms, error=exc.code)
            raise ToolError(exc.code) from exc

        elapsed_ms = round((time.monotonic() - started_at) * 1000)
        await self._events.tool(call_id, name, "finished", result_summary=summary, ms=elapsed_ms)
        return result

    async def _fill_draft(self, **changes: Any) -> None:
        """Show a tool's answer on the bill card at once (values copied from the Ledger API).

        Skipped while a sale waits for the owner, so the held bill stays exactly as it was sent.
        """
        if self._pending_approval_id is not None or self._drafts.draft.status == "awaiting_approval":
            return
        if self._drafts.draft.status in ("saved", "discarded"):
            changes.setdefault("status", "filling")
        await self._drafts.update(**changes)

    @function_tool
    async def lookup_customer(self, name: str) -> dict[str, Any]:
        """Find customer records matching a spoken name.

        Call before using a customer in any sale or payment. A response with no
        matches means the assistant must ask whether to create a new customer.
        A response with several matches or ``confident: false`` means it must
        ask the shopkeeper which customer they mean.

        Args:
            name: The customer name exactly as heard, in any supported script.
        """
        if not name.strip():
            raise ToolError("customer name is required")
        result = await self._call_ledger_tool(
            "lookup_customer",
            {"name": name.strip()},
            "Customer lookup finished",
        )
        customer = customer_from_lookup(result)
        if customer is not None:
            await self._fill_draft(customer=customer)
        return result

    @function_tool
    async def add_customer(self, name: str) -> dict[str, Any]:
        """Create or retrieve a customer after the shopkeeper clearly agrees.

        Copy the complete returned customer object into the draft. The Ledger
        API supplies the id, due, credit limit, and whether it is new.

        Args:
            name: The customer name the shopkeeper agreed to add, in any script.
        """
        if not name.strip():
            raise ToolError("customer name is required")
        result = await self._call_ledger_tool(
            "add_customer",
            {"name": name.strip()},
            "Customer creation completed",
        )
        customer = customer_from_add(result)
        if customer is not None:
            await self._fill_draft(customer=customer)
        return result

    @function_tool
    async def record_payment(self, customer_id: str, amount: str) -> dict[str, Any]:
        """Record a confirmed cash payment for a known customer.

        The Ledger API supplies the recorded amount and resulting balance. Do
        not calculate or alter either value.

        Args:
            customer_id: The selected customer id returned by lookup_customer.
            amount: The amount the shopkeeper said, formatted as a decimal string.
        """
        if not isinstance(customer_id, str) or not customer_id.strip():
            raise ToolError("customer id is required")
        if not isinstance(amount, str) or not amount.strip():
            raise ToolError("payment amount must be a decimal string")

        draft_id = self._drafts.draft.draft_id
        result = await self._call_ledger_tool(
            "record_payment",
            {
                "draft_id": draft_id,
                "customer_id": customer_id.strip(),
                "amount": amount.strip(),
            },
            "Payment recorded",
        )
        if (
            not isinstance(result.get("txn_id"), str)
            or not isinstance(result.get("amount"), str)
            or not isinstance(result.get("customer_balance"), str)
            or not isinstance(result.get("warnings"), list)
        ):
            raise ToolError("ledger_bad_response")

        # The payment stays on the card as saved (who paid, how much, the due now), like a sale.
        warnings = [w["message"] for w in result["warnings"] if isinstance(w, dict) and isinstance(w.get("message"), str)]
        draft = self._drafts.draft
        await self._drafts.replace(
            intent="payment",
            customer=draft.customer,
            items=[],
            total=result["amount"],
            payment="cash",
            missing=[],
            status="saved",
        )
        await self._events.saved(draft_id, result["txn_id"], result["amount"], "cash", warnings, result["customer_balance"])
        # A new draft id for the next entry; the same id again would return this payment, not save a new one.
        await self._drafts.clear()
        return result

    @function_tool
    async def restock(self, items: list[dict[str, Any]]) -> dict[str, Any]:
        """Record a confirmed restock using product ids and whole-number quantities.

        Args:
            items: One to thirty lines with product_id and qty from the product lookup and shopkeeper.
        """
        if not isinstance(items, list) or not 1 <= len(items) <= 30:
            raise ToolError("provide between 1 and 30 restock items")

        normalized_items: list[dict[str, Any]] = []
        for item in items:
            if not isinstance(item, dict):
                raise ToolError("each restock item must include product_id and qty")
            product_id = item.get("product_id")
            qty = item.get("qty")
            if not isinstance(product_id, str) or not product_id.strip():
                raise ToolError("restock product id is required")
            if isinstance(qty, bool) or not isinstance(qty, int) or qty < 1:
                raise ToolError("restock quantity must be a whole number greater than zero")
            normalized_items.append({"product_id": product_id.strip(), "qty": qty})

        result = await self._call_ledger_tool(
            "restock",
            {"draft_id": self._drafts.draft.draft_id, "items": normalized_items},
            "Restock completed",
        )
        txn_id = result.get("txn_id")
        restocked_items = result.get("items")
        if not isinstance(txn_id, str) or not txn_id or not isinstance(restocked_items, list):
            raise ToolError("ledger_bad_response")
        for item in restocked_items:
            if (
                not isinstance(item, dict)
                or not isinstance(item.get("product_id"), str)
                or not isinstance(item.get("name"), str)
                or isinstance(item.get("qty"), bool)
                or not isinstance(item.get("qty"), int)
                or isinstance(item.get("stock_left"), bool)
                or not isinstance(item.get("stock_left"), int)
            ):
                raise ToolError("ledger_bad_response")

        await self._drafts.clear()
        return result

    @function_tool
    async def undo_last(self) -> dict[str, Any]:
        """Undo the caller's own latest ledger entry from today after clear confirmation."""
        result = await self._call_ledger_tool(
            "undo_last",
            {},
            "Latest ledger entry undone",
        )
        txn_id = result.get("txn_id")
        total = result.get("total")
        if not isinstance(txn_id, str) or not txn_id or not isinstance(total, str):
            raise ToolError("ledger_bad_response")
        await self._events.undone(txn_id, total)
        return result

    @function_tool
    async def show_bill(self, txn_id: str | None = None) -> dict[str, Any]:
        """Fetch a saved bill from the Ledger API for the shopkeeper."""
        if txn_id is not None and (not isinstance(txn_id, str) or not txn_id.strip()):
            raise ToolError("transaction id must be a non-empty string")
        result = await self._call_ledger_tool(
            "show_bill",
            {"txn_id": txn_id.strip() if txn_id is not None else None},
            "Bill retrieved",
        )
        payment = result.get("payment")
        if (
            not isinstance(result.get("txn_id"), str)
            or not isinstance(result.get("total"), str)
            or payment not in ("cash", "credit")
            or (result.get("customer") is not None and not isinstance(result.get("customer"), str))
            or (result.get("total_due") is not None and not isinstance(result.get("total_due"), str))
        ):
            raise ToolError("ledger_bad_response")
        return result

    @staticmethod
    def _saved_event_values(
        saved: object,
    ) -> tuple[str, str, Payment, list[str], str | None]:
        if not isinstance(saved, dict):
            raise LedgerApiError("ledger_bad_response")
        txn_id = saved.get("txn_id")
        total = saved.get("total")
        payment = saved.get("payment")
        customer_balance = saved.get("customer_balance")
        warnings = saved.get("warnings")
        if not isinstance(txn_id, str) or not isinstance(total, str):
            raise LedgerApiError("ledger_bad_response")
        if payment == "cash":
            checked_payment: Payment = "cash"
        elif payment == "credit":
            checked_payment = "credit"
        else:
            raise LedgerApiError("ledger_bad_response")
        if customer_balance is not None and not isinstance(customer_balance, str):
            raise LedgerApiError("ledger_bad_response")
        if not isinstance(warnings, list):
            raise LedgerApiError("ledger_bad_response")
        warning_messages: list[str] = []
        for warning in warnings:
            if not isinstance(warning, dict):
                raise LedgerApiError("ledger_bad_response")
            message = warning.get("message")
            if not isinstance(message, str):
                raise LedgerApiError("ledger_bad_response")
            warning_messages.append(message)
        return txn_id, total, checked_payment, warning_messages, customer_balance

    async def _poll_pending_approval(self, approval_id: str, draft_id: str, reason: str) -> None:
        unavailable_reported = False

        async def report_unavailable(_: LedgerApiError) -> None:
            nonlocal unavailable_reported
            if not unavailable_reported:
                await self._events.error(
                    "ledger_unavailable",
                    "The owner's decision cannot be checked right now; the sale is still waiting.",
                    True,
                )
                unavailable_reported = True

        try:
            detail = await wait_for_decision(
                self._ledger,
                approval_id,
                on_unavailable=report_unavailable,
            )
            if detail.get("id") != approval_id or detail.get("draft_id") != draft_id:
                raise LedgerApiError("ledger_bad_response")

            status = detail.get("status")
            if not isinstance(status, str) or status not in ("approved", "rejected", "expired"):
                raise LedgerApiError("ledger_bad_response")

            saved_values = None
            if status == "approved":
                saved_values = self._saved_event_values(detail.get("saved"))

            await self._events.approval(approval_id, draft_id, status, reason)
            if saved_values is not None:
                await self._events.saved(draft_id, *saved_values)
            await self._drafts.clear()
            self._pending_approval_id = None

            outcomes = {
                "approved": "The owner approved the sale. It has been saved.",
                "rejected": "The owner rejected the sale. Nothing was saved. Ask what should change.",
                "expired": "The owner's time to answer ran out. The sale was not saved.",
            }
            await self.session.generate_reply(
                instructions=(
                    f"Say this briefly in the shopkeeper's current language, starting in "
                    f"{LANGUAGE_NAMES[self._language]} if there has been no switch: {outcomes[status]} "
                    "Do not say any numbers and do not call a tool."
                ),
                tool_choice="none",
            )
        except asyncio.CancelledError:
            raise
        except LedgerApiError as exc:
            await self._events.error(
                exc.code,
                "I could not confirm the owner's decision. Do not retry this sale until its status is checked.",
                True,
            )
            await self.session.generate_reply(
                instructions=(
                    "Tell the shopkeeper briefly, in their current language, that the owner's "
                    f"decision could not be checked and they should not retry the sale. Start in "
                    f"{LANGUAGE_NAMES[self._language]} if there has been no switch. Do not say "
                    "any numbers and do not call a tool."
                ),
                tool_choice="none",
            )
        finally:
            self._approval_task = None

    @function_tool
    async def commit(
        self,
        items: list[dict[str, Any]],
        payment: Payment,
        customer_id: str | None = None,
        confirm_duplicate: bool = False,
    ) -> dict[str, Any]:
        """Save the complete sale after the shopkeeper clearly confirms the read-back.

        The worker supplies the current draft_id. If the Ledger API reports
        confirm_duplicate, ask the shopkeeper and retry only after a clear yes
        with confirm_duplicate set to true. If status is pending, never commit
        again; the worker waits for the owner's decision.

        Args:
            items: One to thirty sale lines with product_id, qty, and optional unit_price.
            payment: cash or credit.
            customer_id: The selected customer id, or null for a walk-in cash sale.
            confirm_duplicate: True only after the shopkeeper confirms a likely duplicate.
        """
        # Only the worker's own record of a held sale blocks a commit. The draft's status can't be
        # trusted here: Gemini could set it to awaiting_approval before ever calling commit, and
        # then no approval was created, so the owner was never asked (phone test, 6 Dec).
        if self._pending_approval_id is not None:
            raise ToolError("approval is pending; do not commit again")
        if not isinstance(items, list) or not 1 <= len(items) <= 30:
            raise ToolError("provide between 1 and 30 sale items")

        draft_id = self._drafts.draft.draft_id
        result = await self._call_ledger_tool(
            "commit",
            {
                "draft_id": draft_id,
                "customer_id": customer_id,
                "items": items,
                "payment": payment,
                "confirm_duplicate": confirm_duplicate,
            },
            "Sale commit completed",
        )
        status = result.get("status")
        if status == "saved":
            try:
                saved_values = self._saved_event_values(result)
            except LedgerApiError as exc:
                raise ToolError(exc.code) from exc
            await self._events.saved(draft_id, *saved_values)
            await self._drafts.clear()
            return result
        if status != "pending":
            raise ToolError("ledger_bad_response")

        approval_id = result.get("approval_id")
        reason = result.get("reason")
        if not isinstance(approval_id, str) or not approval_id.strip() or not isinstance(reason, str):
            raise ToolError("ledger_bad_response")
        if reason not in ("credit_over_limit", "unusual_rate", "unknown_customer"):
            raise ToolError("ledger_bad_response")

        self._pending_approval_id = approval_id
        draft = self._drafts.draft
        await self._drafts.replace(
            intent=draft.intent,
            customer=draft.customer,
            items=draft.items,
            total=draft.total,
            payment=draft.payment,
            missing=draft.missing,
            status="awaiting_approval",
        )
        await self._events.approval(approval_id, draft_id, "pending", reason)
        self._approval_task = asyncio.create_task(
            self._poll_pending_approval(approval_id, draft_id, reason)
        )
        return result

    @function_tool
    async def lookup_product(self, names: list[str]) -> dict[str, Any]:
        """Find products matching one or more spoken names.

        Send every product name the shopkeeper mentioned in this call. Ask
        which product they mean when a result has several close matches.

        Args:
            names: Product names exactly as heard, in any supported script.
        """
        try:
            normalized_names = normalize_product_names(names)
        except ValueError as exc:
            raise ToolError(str(exc)) from exc

        result = await self._call_ledger_tool(
            "lookup_product",
            {"names": normalized_names},
            "Product lookup finished",
        )
        items = items_after_product_lookup(self._drafts.draft.items, result)
        if items is not None:
            await self._fill_draft(items=items)
        return result

    @function_tool
    async def calculate_total(self, items: list[dict[str, Any]]) -> dict[str, Any]:
        """Get exact prices and the total for a sale from the Ledger API.

        Each item has a product_id and whole-number qty. Include unit_price only
        when the shopkeeper spoke a different price; it must be a decimal string.
        Never calculate or change any returned price or total.

        Args:
            items: One to thirty sale lines, in the order the shopkeeper said them.
        """
        if not isinstance(items, list) or not 1 <= len(items) <= 30:
            raise ToolError("provide between 1 and 30 sale items")
        result = await self._call_ledger_tool(
            "calculate_total",
            {"items": items},
            "Sale total calculated",
        )
        priced = priced_sale(result)
        if priced is not None:
            await self._fill_draft(intent=self._drafts.draft.intent or "sale", **priced)
        return result

    @function_tool
    async def check_rules(
        self,
        items: list[dict[str, Any]],
        payment: Payment,
        customer_id: str | None = None,
    ) -> dict[str, Any]:
        """Check a sale's Ledger rules before reading back or committing it.

        Send the complete sale lines and payment type. Use a null customer_id
        only for a walk-in cash sale. Treat all returned totals, dues, limits,
        reasons, and warnings as authoritative; do not calculate them.

        Args:
            items: One to thirty sale lines with product_id, qty, and optional unit_price.
            payment: cash or credit.
            customer_id: The selected customer id, or null for a walk-in cash sale.
        """
        if not isinstance(items, list) or not 1 <= len(items) <= 30:
            raise ToolError("provide between 1 and 30 sale items")
        result = await self._call_ledger_tool(
            "check_rules",
            {"customer_id": customer_id, "items": items, "payment": payment},
            "Sale rules checked",
        )
        # The prompt runs check_rules last, right before the read-back: the bill is complete now.
        changes: dict[str, Any] = {"intent": "sale", "missing": [], "status": "ready_for_readback"}
        if payment in ("cash", "credit"):
            changes["payment"] = payment
        if isinstance(result.get("total"), str):
            changes["total"] = result["total"]
        await self._fill_draft(**changes)
        if result.get("needs_approval") is True:
            # For Gemini only (not sent to the app): the hold happens at commit, not here.
            return {**result, "next_step": NEEDS_APPROVAL_NEXT_STEP}
        return result

    @function_tool
    async def update_draft(
        self,
        intent: Intent | None,
        customer: dict[str, Any] | None,
        items: list[dict[str, Any]],
        total: str | None,
        payment: Payment | None,
        missing: list[str],
        status: DraftStatus,
    ) -> dict[str, Any]:
        """Replace and publish the complete current transaction draft.

        Call this after learning or correcting any transaction detail. Pass the
        complete state, not only the changed field. Prices, totals, balances,
        and credit limits must be copied exactly from Ledger API tools; never
        calculate or invent them here.

        Args:
            intent: Current intent: sale, payment, restock, or null if unknown.
            customer: Complete tool-returned customer object, or null if unknown.
            items: Complete list of tool-returned item objects known so far.
            total: Exact total returned by calculate_total, or null if unknown.
            payment: cash, credit, or null if the customer has not said.
            missing: Names of transaction details still needed from the shopkeeper.
            status: Current contract-1 draft status.
        """
        if self._pending_approval_id is not None:
            raise ToolError("approval is pending; do not change the draft")
        if status in WORKER_OWNED_STATUSES:
            # Only commit's answer may put a sale on hold or saved; a hold set here would show
            # "Waiting for owner" while the owner was never asked.
            status = "ready_for_readback" if total is not None else "filling"
        return await self._drafts.replace(
            intent=intent,
            customer=customer,
            items=items,
            total=total,
            payment=payment,
            missing=missing,
            status=status,
        )


async def entrypoint(ctx: JobContext) -> None:
    await ctx.connect()

    try:
        metadata = json.loads(ctx.job.metadata)
    except (TypeError, json.JSONDecodeError) as exc:
        raise ValueError("Agent dispatch metadata must be valid JSON") from exc
    if not isinstance(metadata, dict):
        raise ValueError("Agent dispatch metadata must be a JSON object")

    role = metadata.get("role")
    language = metadata.get("language")
    user_id = metadata.get("user_id")
    shop_id = metadata.get("shop_id")
    if role not in {"owner", "helper"}:
        raise ValueError("Agent dispatch metadata has an invalid role")
    if language not in LANGUAGE_NAMES:
        raise ValueError("Agent dispatch metadata has an invalid language")
    if not isinstance(user_id, str) or not user_id.strip():
        raise ValueError("Agent dispatch metadata has an invalid user_id")
    if not isinstance(shop_id, str) or not shop_id.strip():
        raise ValueError("Agent dispatch metadata has an invalid shop_id")

    async def send(payload: str) -> None:
        await ctx.room.local_participant.publish_data(payload, reliable=True, topic=TOPIC)

    events = EventEmitter(session_id=f"s-{uuid.uuid4().hex[:8]}", send=send)
    draft = DraftState(draft_id=f"d-{uuid.uuid4().hex[:8]}")
    drafts = DraftUpdater(draft, events)
    ledger = LedgerClient.from_environment(user_id)
    background: set[asyncio.Task] = set()
    user_ended_at: float | None = None

    def ctx_task(coro) -> None:
        # Session callbacks are sync; keep a reference so the publish task is not garbage-collected.
        task = asyncio.ensure_future(coro)
        background.add(task)
        task.add_done_callback(background.discard)

    session = AgentSession(
        llm=google.realtime.RealtimeModel(
            model=os.environ.get("GEMINI_LIVE_MODEL", "gemini-3.8-live"),
            vertexai=True,  # Gemini Enterprise Agent Platform, service-account sign-in (D15)
            project=os.environ.get("GCP_PROJECT_ID") or "vocalvyapar",
            location=os.environ.get("GCP_REGION", "asia-south1"),
            # TODO(Niranjan): context_window_compression + session_resumption for D19 (one session per app user)
        )
    )

    @session.on("user_input_transcribed")
    def _on_user_text(ev) -> None:
        ctx_task(events.transcript("user", ev.transcript, ev.is_final))

    @session.on("user_state_changed")
    def _on_user_state(ev) -> None:
        nonlocal user_ended_at
        if ev.new_state == "speaking":
            events.new_turn()
            ctx_task(events.turn("user_started"))
        elif ev.old_state == "speaking":
            user_ended_at = time.monotonic()
            ctx_task(events.turn("user_ended"))

    @session.on("agent_state_changed")
    def _on_agent_state(ev) -> None:
        if ev.new_state == "speaking":
            latency_ms = None
            if user_ended_at is not None:
                latency_ms = round((time.monotonic() - user_ended_at) * 1000)
            ctx_task(events.turn("agent_started", latency_ms=latency_ms))
        elif ev.old_state == "speaking":
            ctx_task(events.turn("agent_ended"))

    agent = CounterAgent(
        instructions=build_instructions(language),
        language=language,
        drafts=drafts,
        events=events,
        ledger=ledger,
    )
    ctx.add_shutdown_callback(agent.aclose)
    await session.start(room=ctx.room, agent=agent)
    await events.resync("ready", role, language)


if __name__ == "__main__":
    cli.run_app(
        WorkerOptions(
            entrypoint_fnc=entrypoint,
            agent_name=os.environ.get("LIVEKIT_AGENT_NAME", "vocal-vyapar-agent"),
        )
    )
