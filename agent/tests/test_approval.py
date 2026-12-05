import asyncio

import pytest

from vv_agent.approval import wait_for_decision
from vv_agent.ledger import LedgerApiError


class FakeApprovalReader:
    def __init__(self, results: list[dict | LedgerApiError]) -> None:
        self._results = iter(results)
        self.calls: list[str] = []

    async def get_approval(self, approval_id: str) -> dict:
        self.calls.append(approval_id)
        result = next(self._results)
        if isinstance(result, LedgerApiError):
            raise result
        return result


def test_waits_two_seconds_between_pending_and_terminal_status():
    async def run() -> None:
        reader = FakeApprovalReader(
            [
                {"status": "pending"},
                {"status": "approved", "saved": {"txn_id": "txn-1"}},
            ]
        )
        waits: list[float] = []
        errors: list[LedgerApiError] = []

        async def sleep(seconds: float) -> None:
            waits.append(seconds)

        async def on_unavailable(error: LedgerApiError) -> None:
            errors.append(error)

        result = await wait_for_decision(
            reader,
            "approval-1",
            on_unavailable=on_unavailable,
            sleep=sleep,
        )

        assert result["status"] == "approved"
        assert reader.calls == ["approval-1", "approval-1"]
        assert waits == [2, 2]
        assert errors == []

    asyncio.run(run())


@pytest.mark.parametrize("status", ["approved", "rejected", "expired"])
def test_returns_each_terminal_approval_status(status: str):
    async def run() -> None:
        reader = FakeApprovalReader([{"status": status}])

        async def sleep(_: float) -> None:
            return None

        async def on_unavailable(_: LedgerApiError) -> None:
            return None

        result = await wait_for_decision(
            reader,
            "approval-1",
            on_unavailable=on_unavailable,
            sleep=sleep,
        )
        assert result["status"] == status

    asyncio.run(run())


def test_retries_temporary_ledger_outage_and_reports_it():
    async def run() -> None:
        reader = FakeApprovalReader(
            [
                LedgerApiError("ledger_unavailable"),
                {"status": "expired"},
            ]
        )
        waits: list[float] = []
        errors: list[LedgerApiError] = []

        async def sleep(seconds: float) -> None:
            waits.append(seconds)

        async def on_unavailable(error: LedgerApiError) -> None:
            errors.append(error)

        result = await wait_for_decision(
            reader,
            "approval-1",
            on_unavailable=on_unavailable,
            sleep=sleep,
        )

        assert result["status"] == "expired"
        assert waits == [2, 2]
        assert [error.code for error in errors] == ["ledger_unavailable"]


def test_rejects_unknown_approval_status():
    async def run() -> None:
        reader = FakeApprovalReader([{"status": "waiting"}])

        async def sleep(_: float) -> None:
            return None

        async def on_unavailable(_: LedgerApiError) -> None:
            return None

        with pytest.raises(LedgerApiError, match="ledger_bad_response"):
            await wait_for_decision(
                reader,
                "approval-1",
                on_unavailable=on_unavailable,
                sleep=sleep,
            )

    asyncio.run(run())
