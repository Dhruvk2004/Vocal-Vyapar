# Vocal Vyapar

**Status:** prototype build (shortlisted 30 Nov 2026, due 6 Dec 2026). Work split and contracts: [`AGENTS.md`](AGENTS.md).
Decisions and log: [`context/handoff.md`](context/handoff.md).

## What we're building

A voice agent for small grocery shop counters in India. The shopkeeper or helper speaks a sale in Hindi, Tamil,
Telugu, English or a mix; Gemini 3.8 Live understands it, asks one short question for each missing detail, and
calls our deterministic Ledger API for every customer, price, total and rule check. It reads the total back and
saves only on confirmation, updating the sale, stock and credit ledgers in one step. A helper's risky entry goes
to the owner's phone for Approve or Reject. The app shows every step the agent takes, with its reply time.

```
Flutter app ──WebRTC──▶ LiveKit Cloud room ◀──▶ agent worker (LiveKit Agents, Compute Engine VM)
     ▲                                              │  ▲ Gemini 3.8 Live (Agent Platform, service account)
     └──── contract-1 events (topic agent-events) ──┘  │
                                                       └──HTTPS──▶ Ledger API (FastAPI, Cloud Run) ──▶ Cloud SQL
owner's phone ◀── FCM push (approval) ── Ledger API
```

## Problem statement (summary)

PS 02, Voice-Driven Agentic Workflow Automation: a voice-first agent that completes a real business workflow from
native-audio speech, handles multilingual or code-switched input, calls tools, shows its workflow and latency,
keeps transactions safe, and brings a human in where judgement is needed.

## Judging criteria → where we address it

Idea-stage rubric; check the prototype-stage criteria (open question Q10).

| Weight | Criterion | Where we address it |
|---|---|---|
| 25% | Gemini Enterprise capability | Gemini 3.8 Live on Gemini Enterprise Agent Platform, service account, no API key (`agent/`) |
| 25% | Product quality | Read-back before save, exact maths, undo, owner approval (`backend/`, `app/`); `make smoke` |
| 20% | Impact | Voice records for shops that don't type; credit and stock always up to date |
| 20% | Innovation | Native-audio agent with deterministic tools; live action log with reply time (contract 1) |
| 10% | Community (LinkedIn) | Posts during the build |
| Judges' ask | Code-switching, barge-in, noisy counter, measured latency | Demo video; `turn.latency_ms` shown in the app; `interrupted` event |

## Repo layout

```
app/        # A, Dhruv: Flutter counter app (LiveKit call, screens driven by contract-1 events)
agent/      # B, Niranjan: LiveKit Agents worker (Gemini 3.8 Live, tools, events)
backend/    # C, Khushbu: Ledger API (FastAPI, Cloud SQL, rules, approvals, FCM)
contracts/  # shared: agent-events (fixed), schema, sample recording, checker; seed (planned)
context/    # shared: handoff.md (decisions, open questions, log); architecture/ (system and voice-turn design)
```

## Quickstart

```bash
cp .env.example .env     # fill in values; never commit .env
make setup               # Python venv (backend + agent) and Flutter packages
make smoke               # contract check + backend, agent and app tests
```

How to run each part: [`app/README.md`](app/README.md), [`agent/README.md`](agent/README.md),
[`backend/README.md`](backend/README.md).

## Team

Net-Workers: Dhruv, Niranjan, Khushbu. See [`AGENTS.md`](AGENTS.md).
