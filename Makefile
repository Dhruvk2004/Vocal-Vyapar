# Shared file: edit by PR, tag the owners (AGENTS.md).
PY ?= python3.11
VENV := .venv
BIN := $(VENV)/bin

.PHONY: setup smoke contracts-check backend-test agent-test app-test

setup:            ## one-time: Python venv for backend + agent, Flutter packages
	$(PY) -m venv $(VENV)
	$(BIN)/pip install -q -r backend/requirements-dev.txt -r agent/requirements-dev.txt
	cd app && flutter pub get

contracts-check:  ## sample recording matches contract 1
	$(BIN)/python contracts/check_events.py contracts/fixtures/agent-events.sample.jsonl

backend-test:
	cd backend && ../$(BIN)/python -m pytest -q

agent-test:
	cd agent && ../$(BIN)/python -m pytest -q

app-test:
	cd app && flutter test

smoke: contracts-check backend-test agent-test app-test   ## must pass before every merge (rule 2)
	@echo "smoke: all green"
