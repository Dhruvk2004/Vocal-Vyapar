"""Tests for the in-memory, contract-1 transaction draft."""

import asyncio
import sys
from pathlib import Path

CONTRACTS = Path(__file__).resolve().parents[2] / "contracts"
sys.path.insert(0, str(CONTRACTS))

from check_events import VALIDATOR  # noqa: E402
from vv_agent.draft import DraftState, DraftUpdater  # noqa: E402


class FakeEvents:
    def __init__(self) -> None:
        self.snapshots: list[dict | None] = []

    async def draft(self, snapshot: dict | None) -> dict:
        self.snapshots.append(snapshot)
        return {}


def test_draft_snapshot_matches_contract_schema():
    draft = DraftState(
        draft_id="d-0001",
        intent="sale",
        customer={
            "id": "c-meena",
            "name": "Meena didi",
            "due": "550.00",
            "credit_limit": "600.00",
        },
        items=[
            {
                "product_id": "p-parleg",
                "name": "Parle-G",
                "qty": 5,
                "unit_price": "10.00",
                "line_total": "50.00",
            }
        ],
        total="50.00",
        payment="cash",
        missing=[],
        status="ready_for_readback",
    )

    event = {
        "v": 1,
        "type": "draft",
        "seq": 1,
        "ts": "2026-12-02T10:00:00.000Z",
        "session_id": "s-test",
        "turn_id": "t-0001",
        "data": draft.snapshot(),
    }

    assert list(VALIDATOR.iter_errors(event)) == []


def test_snapshot_is_not_changed_by_later_draft_edits():
    draft = DraftState(draft_id="d-0001", missing=["payment"])
    sent_snapshot = draft.snapshot()

    draft.missing.clear()
    draft.items.append({"product_id": "p-1"})

    assert sent_snapshot["missing"] == ["payment"]
    assert sent_snapshot["items"] == []


def test_updater_replaces_and_publishes_the_full_draft():
    async def run() -> None:
        events = FakeEvents()
        updater = DraftUpdater(DraftState(draft_id="d-0001"), events)

        snapshot = await updater.replace(
            intent="sale",
            customer={"id": "c-1", "name": "Meena didi"},
            items=[],
            total=None,
            payment=None,
            missing=["payment"],
            status="filling",
        )

        assert snapshot["draft_id"] == "d-0001"
        assert snapshot["missing"] == ["payment"]
        assert events.snapshots == [snapshot]

        await updater.clear()
        assert events.snapshots[-1] is None
        assert updater.draft.intent is None
        assert updater.draft.items == []
        assert updater.draft.draft_id != "d-0001"

    asyncio.run(run())
