"""Builds and sends agent events exactly as contract 1 says (contracts/agent-events.md).

Pure Python on purpose: no LiveKit import, so it is unit-tested against the contract schema.
The worker passes in a `send` coroutine that publishes on LiveKit topic `agent-events`.
"""
from __future__ import annotations

import json
from datetime import datetime, timezone
from typing import Any, Awaitable, Callable

TOPIC = "agent-events"
VERSION = 1

Send = Callable[[str], Awaitable[None]]


def now_ts() -> str:
    """UTC time with milliseconds, e.g. 2026-12-01T10:15:04.210Z."""
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"


class EventEmitter:
    """One per Gemini session. Owns `seq` so it always goes up by 1 (contract 1, section 2)."""

    def __init__(self, session_id: str, send: Send) -> None:
        self.session_id = session_id
        self._send = send
        self._seq = 0
        self.turn_id: str | None = None
        self._turn_no = 0
        self.last_draft: dict[str, Any] | None = None  # re-sent on every reconnect (section 4)
        self.pending_approval: dict[str, Any] | None = None

    def new_turn(self) -> str:
        self._turn_no += 1
        self.turn_id = f"t-{self._turn_no:04d}"
        return self.turn_id

    async def emit(self, type_: str, data: dict[str, Any] | None, *, turn_id: str | None = ...) -> dict:
        self._seq += 1
        event = {
            "v": VERSION,
            "type": type_,
            "seq": self._seq,
            "ts": now_ts(),
            "session_id": self.session_id,
            "turn_id": self.turn_id if turn_id is ... else turn_id,
            "data": data,
        }
        await self._send(json.dumps(event, ensure_ascii=False))
        return event

    # --- one helper per type, in contract order -------------------------------------------
    async def session(self, state: str, role: str, language: str) -> dict:
        return await self.emit("session", {"state": state, "role": role, "language": language}, turn_id=None)

    async def transcript(self, speaker: str, text: str, final: bool) -> dict:
        return await self.emit("transcript", {"speaker": speaker, "text": text, "final": final})

    async def turn(self, phase: str, latency_ms: int | None = None) -> dict:
        data: dict[str, Any] = {"phase": phase}
        if latency_ms is not None:
            data["latency_ms"] = latency_ms
        return await self.emit("turn", data)

    async def tool(self, call_id: str, name: str, status: str, **extra: Any) -> dict:
        return await self.emit("tool", {"call_id": call_id, "name": name, "status": status, **extra})

    async def draft(self, snapshot: dict[str, Any] | None) -> dict:
        self.last_draft = snapshot
        return await self.emit("draft", snapshot)

    async def readback(self, draft_id: str, text: str, total: str, payment: str) -> dict:
        return await self.emit("readback", {"draft_id": draft_id, "text": text, "total": total, "payment": payment})

    async def saved(self, draft_id: str, txn_id: str, total: str, payment: str,
                    warnings: list[str] | None = None, customer_balance: str | None = None) -> dict:
        data: dict[str, Any] = {"draft_id": draft_id, "txn_id": txn_id, "total": total, "payment": payment,
                                "warnings": warnings or []}
        if customer_balance is not None:
            data["customer_balance"] = customer_balance
        return await self.emit("saved", data)

    async def approval(self, approval_id: str, draft_id: str, status: str, reason: str) -> dict:
        data = {"approval_id": approval_id, "draft_id": draft_id, "status": status, "reason": reason}
        self.pending_approval = data if status == "pending" else None
        return await self.emit("approval", data)

    async def interrupted(self) -> dict:
        return await self.emit("interrupted", {})

    async def undone(self, txn_id: str, total: str) -> dict:
        return await self.emit("undone", {"txn_id": txn_id, "total": total})

    async def error(self, code: str, message: str, recoverable: bool) -> dict:
        return await self.emit("error", {"code": code, "message": message, "recoverable": recoverable})

    async def resync(self, state: str, role: str, language: str) -> None:
        """Contract 1, section 4: after any (re)join or GoAway resume."""
        await self.session(state, role, language)
        await self.draft(self.last_draft)
        if self.pending_approval:
            await self.emit("approval", self.pending_approval)
