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
