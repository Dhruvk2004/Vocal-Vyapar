"""Every event the worker can build must pass contract 1 (contracts/agent-events.schema.json)."""
import asyncio
import json
import sys
from pathlib import Path

CONTRACTS = Path(__file__).resolve().parents[2] / "contracts"
sys.path.insert(0, str(CONTRACTS))
from check_events import VALIDATOR, check_file  # noqa: E402

from vv_agent.events import EventEmitter  # noqa: E402

DRAFT = {
    "draft_id": "d-1", "intent": "sale", "customer": {"id": "c-1", "name": "Meena didi", "due": "550.00", "credit_limit": "600.00"},
    "items": [{"product_id": "p-1", "name": "Parle-G", "qty": 5, "unit_price": "10.00", "line_total": "50.00"}],
    "total": "50.00", "payment": "cash", "missing": [], "status": "ready_for_readback",
}


def build_all() -> list[dict]:
    sent: list[str] = []

    async def send(payload: str) -> None:
        sent.append(payload)

    async def run() -> None:
        e = EventEmitter("s-test", send)
        await e.session("ready", "helper", "hi")
        e.new_turn()
        await e.turn("user_started")
        await e.transcript("user", "Meena didi, 5 Parle-G", True)
        await e.turn("user_ended")
        await e.tool("call-1", "calculate_total", "started", args={"draft_id": "d-1"})
        await e.tool("call-1", "calculate_total", "finished", result_summary="Total 50.00", ms=90)
        await e.draft(DRAFT)
        await e.readback("d-1", "₹50 cash, theek hai?", "50.00", "cash")
        await e.turn("agent_started", latency_ms=950)
        await e.interrupted()
        await e.approval("a-1", "d-1", "pending", "credit_over_limit")
        await e.approval("a-1", "d-1", "approved", "credit_over_limit")
        await e.saved("d-1", "txn-1", "50.00", "cash", warnings=["Parle-G low stock"], customer_balance="0.00")
        await e.draft(None)
        await e.undone("txn-1", "50.00")
        await e.error("ledger_timeout", "Ledger API did not answer", True)
        await e.resync("reconnecting", "helper", "hi")

    asyncio.run(run())
    return [json.loads(p) for p in sent]


def test_every_built_event_matches_the_schema():
    events = build_all()
    assert {e["type"] for e in events} == {
        "session", "transcript", "turn", "tool", "draft", "readback", "saved",
        "approval", "interrupted", "undone", "error",
    }
    for event in events:
        errors = list(VALIDATOR.iter_errors(event))
        assert not errors, (event, [e.message for e in errors])


def test_seq_goes_up_by_one(tmp_path):
    f = tmp_path / "rec.jsonl"
    f.write_text("\n".join(json.dumps(e, ensure_ascii=False) for e in build_all()), encoding="utf-8")
    assert check_file(f) == []


def test_sample_fixture_passes():
    assert check_file(CONTRACTS / "fixtures" / "agent-events.sample.jsonl") == []


def test_float_money_is_rejected():
    bad = {"v": 1, "type": "undone", "seq": 1, "ts": "2026-12-01T10:00:00.000Z", "session_id": "s",
           "turn_id": None, "data": {"txn_id": "t", "total": 50.0}}
    assert list(VALIDATOR.iter_errors(bad))
