"""LiveKit agent worker (owner: Niranjan). SKELETON: wires Gemini Live to the room and to contract 1.

Run on a laptop without the app:   python -m vv_agent.worker console
Run against LiveKit Cloud:         python -m vv_agent.worker dev
"""
from __future__ import annotations

import asyncio
import os
import uuid

from dotenv import load_dotenv
from livekit.agents import Agent, AgentSession, JobContext, WorkerOptions, cli
from livekit.plugins import google

from vv_agent.events import TOPIC, EventEmitter
from vv_agent.prompts import build_instructions

load_dotenv()


class CounterAgent(Agent):
    """Tools go here as @function_tool methods; each one calls the Ledger API (contract 2) and emits `tool`
    events. TODO(Niranjan): lookup_customer, lookup_product, update_draft, calculate_total, check_rules,
    commit, undo_last, record_payment, restock, show_bill."""


async def entrypoint(ctx: JobContext) -> None:
    await ctx.connect()

    # TODO(Dhruv + Niranjan): role and language arrive with the app participant (contract 3, open).
    role, language = "owner", "hi"

    async def send(payload: str) -> None:
        await ctx.room.local_participant.publish_data(payload, reliable=True, topic=TOPIC)

    events = EventEmitter(session_id=f"s-{uuid.uuid4().hex[:8]}", send=send)
    background: set[asyncio.Task] = set()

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
        if ev.new_state == "speaking":
            events.new_turn()
            ctx_task(events.turn("user_started"))
        elif ev.old_state == "speaking":
            ctx_task(events.turn("user_ended"))
            # TODO(Niranjan): start the latency clock here; send latency_ms on agent_started

    @session.on("agent_state_changed")
    def _on_agent_state(ev) -> None:
        if ev.new_state == "speaking":
            ctx_task(events.turn("agent_started"))
        elif ev.old_state == "speaking":
            ctx_task(events.turn("agent_ended"))

    await session.start(room=ctx.room, agent=CounterAgent(instructions=build_instructions(language)))
    await events.resync("ready", role, language)


if __name__ == "__main__":
    cli.run_app(WorkerOptions(entrypoint_fnc=entrypoint))
