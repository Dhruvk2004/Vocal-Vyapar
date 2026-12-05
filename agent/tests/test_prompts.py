"""Guardrails for the worker's system prompt."""

from vv_agent.prompts import build_instructions


def test_prompt_uses_selected_starting_language():
    prompt = build_instructions("ta")

    assert "Speak in Tamil unless the shopkeeper switches." in prompt


def test_prompt_keeps_non_negotiable_ledger_safety_rules():
    prompt = build_instructions("hi")

    assert "must never calculate" in prompt
    assert "Ledger API tools" in prompt
    assert "Never call commit before the read-back and a clear yes." in prompt
    assert "Never guess." in prompt


def test_prompt_uses_add_customer_result_without_inventing_customer_fields():
    prompt = build_instructions("hi")

    assert "copy its complete returned customer object into the" in prompt
    assert "including is_new exactly as returned" in prompt
    assert "If is_new is false, treat the" in prompt


def test_prompt_requires_payment_confirmation_and_uses_ledger_values():
    prompt = build_instructions("hi")

    assert "Call record_payment only" in prompt
    assert "report its returned amount and balance exactly" in prompt


def test_prompt_requires_restock_confirmation_and_uses_ledger_stock():
    prompt = build_instructions("hi")

    assert "call restock only after a clear yes" in prompt
    assert "Report the returned stock_left values exactly." in prompt


def test_prompt_requires_confirmation_for_undo_and_uses_ledger_result():
    prompt = build_instructions("hi")

    assert "ask for a clear yes, then call undo_last" in prompt
    assert "use the returned txn_id and total." in prompt


def test_prompt_uses_show_bill_response_without_calculating():
    prompt = " ".join(build_instructions("hi").split())

    assert "call show_bill and read only its returned fields" in prompt
    assert "never calculate or change the total or due." in prompt
