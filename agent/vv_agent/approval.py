"""Poll a held sale until the Ledger API reports its terminal approval status."""
from __future__ import annotations

import asyncio
from collections.abc import Awaitable, Callable
from typing import Any, Protocol

from vv_agent.ledger import LedgerApiError


class ApprovalReader(Protocol):
    async def get_approval(self, approval_id: str) -> dict[str, Any]: ...


Sleep = Callable[[float], Awaitable[None]]
OnUnavailable = Callable[[LedgerApiError], Awaitable[None]]


async def wait_for_decision(
    reader: ApprovalReader,
    approval_id: str,
    *,
    on_unavailable: OnUnavailable,
    sleep: Sleep = asyncio.sleep,
) -> dict[str, Any]:
    while True:
        await sleep(2)
        try:
            detail = await reader.get_approval(approval_id)
        except LedgerApiError as exc:
            if exc.code != "ledger_unavailable":
                raise
            await on_unavailable(exc)
            continue

        status = detail.get("status")
        if status in {"approved", "rejected", "expired"}:
            return detail
        if status != "pending":
            raise LedgerApiError("ledger_bad_response")
