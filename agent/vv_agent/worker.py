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

from vv_agent.draft import DraftState, DraftStatus, DraftUpdater, Intent, Payment
from vv_agent.events import TOPIC, EventEmitter
from vv_agent.ledger import LedgerApiError, LedgerClient
from vv_agent.prompts import LANGUAGE_NAMES, build_instructions

load_dotenv()


class CounterAgent(Agent):
    """The in-room voice agent and its local/ledger function tools."""

    def __init__(self, *, instructions: str, drafts: DraftUpdater, events: EventEmitter, ledger: LedgerClient) -> None:
        self._drafts = drafts
        self._events = events
        self._ledger = ledger
        super().__init__(instructions=instructions)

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
        return await self._call_ledger_tool(
            "lookup_customer",
            {"name": name.strip()},
            "Customer lookup finished",
        )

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
            project=os.environ.get("GCP_PROJECT_ID"),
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

    await session.start(
        room=ctx.room,
        agent=CounterAgent(
            instructions=build_instructions(language),
            drafts=drafts,
            events=events,
            ledger=ledger,
        ),
    )
    await events.resync("ready", role, language)


if __name__ == "__main__":
    cli.run_app(
        WorkerOptions(
            entrypoint_fnc=entrypoint,
            agent_name=os.environ.get("LIVEKIT_AGENT_NAME", "vocal-vyapar-agent"),
        )
    )
