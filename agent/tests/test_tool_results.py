"""Tools hand their Ledger answer back to Gemini, and the bill card fills in from tool results.

On 5 Dec a phone test showed record_payment called 94 times in one call: it returned nothing, so Gemini kept
asking again. It also showed the bill card staying empty until the end, because only Gemini's update_draft
published it.
"""
from __future__ import annotations

import asyncio
from typing import Any

import pytest

from vv_agent.draft import DraftState, DraftUpdater
from vv_agent.draft_fill import (
    customer_from_add,
    customer_from_lookup,
    items_after_product_lookup,
    priced_sale,
)
from vv_agent.worker import CounterAgent

MEENA = {"id": "c-meena", "name": "Meena didi", "due": "550.00", "credit_limit": "600.00", "confident": True}
MAGGI = {"product_id": "p-maggi", "name": "Maggi", "unit_price": "14.00", "stock_left": 30, "confident": True}
LAYS = {"product_id": "p-lays", "name": "Lays", "unit_price": "20.00", "stock_left": 15, "confident": True}
PRICED = {
    "items": [
        {"product_id": "p-maggi", "name": "Maggi", "qty": 2, "unit_price": "14.00", "line_total": "28.00"},
        {"product_id": "p-lays", "name": "Lays", "qty": 1, "unit_price": "20.00", "line_total": "20.00"},
    ],
    "total": "48.00",
}


class FakeEvents:
    def __init__(self) -> None:
        self.drafts: list[dict[str, Any] | None] = []
        self.undone_calls: list[tuple[str, str]] = []
        self.saved_calls: list[tuple[Any, ...]] = []
        self.approvals: list[tuple[str, str, str, str]] = []

    async def draft(self, snapshot: dict[str, Any] | None) -> dict[str, Any]:
        self.drafts.append(snapshot)
        return {}

    async def tool(self, *args: Any, **kwargs: Any) -> dict[str, Any]:
        return {}

    async def saved(self, *args: Any) -> dict[str, Any]:
        self.saved_calls.append(args)
        return {}

    async def approval(self, approval_id: str, draft_id: str, status: str, reason: str) -> dict[str, Any]:
        self.approvals.append((approval_id, draft_id, status, reason))
        return {}

    async def undone(self, txn_id: str, total: str) -> dict[str, Any]:
        self.undone_calls.append((txn_id, total))
        return {}


class FakeLedger:
    def __init__(self, answers: dict[str, dict[str, Any]]) -> None:
        self.answers = answers
        self.calls: list[tuple[str, dict[str, Any]]] = []

    async def post_tool(self, name: str, args: dict[str, Any]) -> dict[str, Any]:
        self.calls.append((name, args))
        return self.answers[name]

    async def aclose(self) -> None:
        pass


def make_agent(answers: dict[str, dict[str, Any]]) -> tuple[CounterAgent, FakeEvents, FakeLedger, DraftUpdater]:
    events = FakeEvents()
    drafts = DraftUpdater(DraftState(draft_id="d-first"), events)
    ledger = FakeLedger(answers)
    agent = CounterAgent(instructions="test", language="hi", drafts=drafts, events=events, ledger=ledger)
    return agent, events, ledger, drafts


# ---- every tool answers Gemini ------------------------------------------------------------------


def test_record_payment_returns_the_ledger_answer_and_starts_a_new_draft():
    answer = {"txn_id": "t-9", "amount": "200.00", "customer_balance": "350.00", "warnings": []}
    agent, events, ledger, drafts = make_agent({"record_payment": answer})

    result = asyncio.run(agent.record_payment("c-meena", "200"))

    assert result == answer
    assert ledger.calls == [("record_payment", {"draft_id": "d-first", "customer_id": "c-meena", "amount": "200"})]
    assert events.drafts[-1] is None
    assert drafts.draft.draft_id != "d-first"


def test_a_saved_payment_stays_on_the_card_with_the_due_now():
    answer = {"txn_id": "t-9", "amount": "200.00", "customer_balance": "350.00", "warnings": []}
    agent, events, _, _ = make_agent({"lookup_customer": {"matches": [MEENA]}, "record_payment": answer})
    asyncio.run(agent.lookup_customer("Meena didi"))

    asyncio.run(agent.record_payment("c-meena", "200"))

    shown = events.drafts[-2]
    assert shown["intent"] == "payment"
    assert shown["status"] == "saved"
    assert shown["total"] == "200.00"
    assert shown["customer"]["name"] == "Meena didi"
    assert events.saved_calls == [("d-first", "t-9", "200.00", "cash", [], "350.00")]


def test_restock_returns_the_ledger_answer():
    answer = {"txn_id": "t-5", "items": [{"product_id": "p-maggi", "name": "Maggi", "qty": 10, "stock_left": 40}]}
    agent, _, _, _ = make_agent({"restock": answer})

    assert asyncio.run(agent.restock([{"product_id": "p-maggi", "qty": 10}])) == answer


def test_undo_last_returns_the_ledger_answer_and_sends_undone():
    answer = {"txn_id": "t-3", "total": "48.00"}
    agent, events, _, _ = make_agent({"undo_last": answer})

    assert asyncio.run(agent.undo_last()) == answer
    assert events.undone_calls == [("t-3", "48.00")]


# ---- the bill card fills in while the shopkeeper talks ------------------------------------------


def test_one_confident_customer_goes_on_the_bill_at_once():
    agent, events, _, drafts = make_agent({"lookup_customer": {"matches": [MEENA]}})

    asyncio.run(agent.lookup_customer("Meena didi"))

    assert drafts.draft.customer == {"id": "c-meena", "name": "Meena didi", "due": "550.00", "credit_limit": "600.00"}
    assert events.drafts[-1]["customer"]["name"] == "Meena didi"


@pytest.mark.parametrize(
    "matches",
    [[], [dict(MEENA, confident=False)], [MEENA, dict(MEENA, id="c-meena-2", name="Meena")]],
)
def test_no_customer_on_the_bill_while_it_is_unsure(matches):
    agent, events, _, drafts = make_agent({"lookup_customer": {"matches": matches}})

    asyncio.run(agent.lookup_customer("Meena"))

    assert drafts.draft.customer is None
    assert events.drafts == []


def test_new_customer_carries_is_new():
    answer = {"id": "c-gopal", "name": "Gopal bhaiya", "due": "0.00", "credit_limit": "500.00", "is_new": True}
    agent, _, _, drafts = make_agent({"add_customer": answer})

    asyncio.run(agent.add_customer("Gopal bhaiya"))

    assert drafts.draft.customer == {
        "id": "c-gopal", "name": "Gopal bhaiya", "due": "0.00", "credit_limit": "500.00", "is_new": True
    }


def test_products_appear_with_list_price_before_the_quantity_is_known():
    answer = {"results": [{"query": "maggi", "matches": [MAGGI]}, {"query": "lays", "matches": [LAYS]}]}
    agent, _, _, drafts = make_agent({"lookup_product": answer})

    asyncio.run(agent.lookup_product(["maggi", "lays"]))

    assert drafts.draft.items == [
        {"product_id": "p-maggi", "name": "Maggi", "qty": None, "unit_price": "14.00", "line_total": None},
        {"product_id": "p-lays", "name": "Lays", "qty": None, "unit_price": "20.00", "line_total": None},
    ]


def test_calculate_total_puts_the_ledger_prices_and_total_on_the_bill():
    agent, _, _, drafts = make_agent({"calculate_total": PRICED})

    asyncio.run(agent.calculate_total([{"product_id": "p-maggi", "qty": 2}, {"product_id": "p-lays", "qty": 1}]))

    assert drafts.draft.items == PRICED["items"]
    assert drafts.draft.total == "48.00"
    assert drafts.draft.intent == "sale"


def test_check_rules_completes_the_bill_for_the_read_back():
    rules = {"needs_approval": False, "reasons": [], "warnings": [], "total": "48.00"}
    agent, events, _, drafts = make_agent({"calculate_total": PRICED, "check_rules": rules})
    asyncio.run(agent.calculate_total([{"product_id": "p-maggi", "qty": 2}, {"product_id": "p-lays", "qty": 1}]))

    asyncio.run(agent.check_rules([{"product_id": "p-maggi", "qty": 2}], "cash", None))

    snapshot = events.drafts[-1]
    assert snapshot["payment"] == "cash"
    assert snapshot["total"] == "48.00"
    assert snapshot["status"] == "ready_for_readback"
    assert snapshot["missing"] == []
    assert snapshot["items"] == PRICED["items"]


def test_a_held_sale_keeps_its_bill_unchanged():
    agent, events, _, drafts = make_agent({"lookup_customer": {"matches": [MEENA]}})
    agent._pending_approval_id = "a-1"

    asyncio.run(agent.lookup_customer("Meena didi"))

    assert drafts.draft.customer is None
    assert events.drafts == []


# ---- the helpers copy, never calculate ------------------------------------------------------------


def test_helpers_ignore_malformed_answers():
    assert customer_from_lookup({}) is None
    assert customer_from_add({"name": "x"}) is None
    assert items_after_product_lookup([], {"results": [{"matches": [dict(MAGGI, confident=False)]}]}) is None
    assert priced_sale({"items": [], "total": 48}) is None


def test_product_already_on_the_bill_is_not_added_twice():
    current = [{"product_id": "p-maggi", "name": "Maggi", "qty": 2, "unit_price": "14.00", "line_total": "28.00"}]

    assert items_after_product_lookup(current, {"results": [{"matches": [MAGGI]}]}) is None


def test_update_changes_only_the_named_fields():
    events = FakeEvents()
    drafts = DraftUpdater(DraftState(draft_id="d-1", payment="cash"), events)

    asyncio.run(drafts.update(total="20.00"))

    assert drafts.draft.payment == "cash"
    assert events.drafts[-1]["total"] == "20.00"
    with pytest.raises(ValueError):
        asyncio.run(drafts.update(price="1"))


def test_bill_card_events_from_tool_results_match_contract_1():
    import json
    from pathlib import Path

    import jsonschema

    from vv_agent.events import EventEmitter

    schema = json.loads((Path(__file__).parents[2] / "contracts" / "agent-events.schema.json").read_text())
    sent: list[dict[str, Any]] = []

    async def send(payload: str) -> None:
        sent.append(json.loads(payload))

    async def run() -> None:
        events = EventEmitter("s-test", send)
        drafts = DraftUpdater(DraftState(draft_id="d-1"), events)
        ledger = FakeLedger(
            {
                "lookup_customer": {"matches": [MEENA]},
                "lookup_product": {"results": [{"query": "maggi", "matches": [MAGGI]}]},
                "calculate_total": PRICED,
                "check_rules": {"needs_approval": False, "reasons": [], "warnings": [], "total": "48.00"},
            }
        )
        agent = CounterAgent(instructions="test", language="hi", drafts=drafts, events=events, ledger=ledger)
        events.new_turn()
        await agent.lookup_customer("Meena didi")
        await agent.lookup_product(["maggi"])
        await agent.calculate_total([{"product_id": "p-maggi", "qty": 2}, {"product_id": "p-lays", "qty": 1}])
        await agent.check_rules([{"product_id": "p-maggi", "qty": 2}], "credit", "c-meena")

    asyncio.run(run())

    validator = jsonschema.Draft202012Validator(schema)
    drafts_sent = [event for event in sent if event["type"] == "draft"]
    assert len(drafts_sent) == 4
    for event in sent:
        assert not list(validator.iter_errors(event)), event


# ---- a held sale is held by commit, never by Gemini ---------------------------------------------


@pytest.mark.parametrize("status", ["awaiting_approval", "saved", "discarded"])
def test_gemini_cannot_set_a_status_only_commit_sets(status):
    agent, events, _, drafts = make_agent({})

    asyncio.run(agent.update_draft("sale", MEENA, PRICED["items"], "48.00", "credit", [], status))

    assert drafts.draft.status == "ready_for_readback"
    assert events.drafts[-1]["status"] == "ready_for_readback"


def test_commit_goes_through_after_gemini_marked_the_draft_on_hold():
    """5 Dec: the web helper saw "on hold" but commit was refused, so the owner was never asked."""
    held = {"status": "pending", "approval_id": "a-1", "reason": "credit_over_limit"}
    agent, events, ledger, drafts = make_agent({"commit": held})
    drafts.draft.status = "awaiting_approval"  # as an older worker let Gemini do
    agent._poll_pending_approval = _no_poll  # type: ignore[method-assign]

    async def run() -> None:
        await agent.commit([{"product_id": "p-maggi", "qty": 2}], "credit", "c-meena", False)

    asyncio.run(run())

    assert [name for name, _ in ledger.calls] == ["commit"]
    assert events.approvals == [("a-1", "d-first", "pending", "credit_over_limit")]
    assert agent._pending_approval_id == "a-1"


def test_check_rules_tells_gemini_the_hold_happens_at_commit():
    rules = {"needs_approval": True, "reasons": ["credit_over_limit"], "warnings": [], "total": "90.00"}
    agent, events, _, drafts = make_agent({"check_rules": rules})

    result = asyncio.run(agent.check_rules([{"product_id": "p-maggi", "qty": 2}], "credit", "c-meena"))

    assert "commit" in result["next_step"]
    assert drafts.draft.status == "ready_for_readback"
    assert "next_step" not in rules  # the Ledger answer itself is untouched


async def _no_poll(*_: Any) -> None:
    return None
