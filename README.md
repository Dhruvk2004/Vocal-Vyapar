# Vocal Vyapar

**Status:** prototype build (shortlisted 30 Nov 2026; prototype and a 1–2 minute demo video due 6 Dec 2026;
evaluation 7–13 Dec; demo day 18–19 Dec). Work split and contracts: [`AGENTS.md`](AGENTS.md).
Decisions and log: [`context/handoff.md`](context/handoff.md).

## What we're building

A voice agent for small grocery shop counters in India. The shopkeeper or helper speaks a sale in Hindi, Tamil,
Telugu, English or a mix; Gemini 3.8 Live understands it, asks one short question for each missing detail, and
calls our deterministic Ledger API for every customer, price, total and rule check. It reads the total back and
saves only on confirmation, updating the sale, stock and credit ledgers in one step. A helper's risky entry goes
to the owner's phone for Approve or Reject. The app shows every step the agent takes, with its reply time.
Everyone signs in with email or Google; a helper joins the owner's shop with a 6-character shop code.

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

Prototype-stage rubric from the [contest page](https://hack2skill.com/event/buildwithgemini/), checked 4 Dec 2026
(R20). Judging is a technical pre-screen, rubric scoring, then a jury round with Google Cloud SMEs.

| Weight | Criterion: what's assessed | Where we address it |
|---|---|---|
| 20% | **Use case & business impact:** whether the problem is real, and whether the solution would actually be adopted | Kirana counters keep sales and credit (udhaar) on paper or in memory. Speaking is faster than typing at a busy counter, in the shopkeeper's own language (Hindi, Tamil, Telugu, English or a mix). Credit limits and owner approval protect money; dues, stock and today's cash are always current (`backend/`, `app/`) |
| 25% | **Gemini Enterprise capability:** depth and correctness of Gemini Enterprise usage, and the agentic design behind it | Gemini 3.8 Live, native audio, on Gemini Enterprise Agent Platform with a service account and no API key (`agent/vv_agent/worker.py`, D15). Agentic design: the model understands, asks one question per missing detail and calls tools; the deterministic Ledger API owns every price, total, rule check and save (contract 2); risky entries go to a human, the owner (contract 4) |
| 25% | **Product quality & execution:** whether the prototype works, how it's built, and how complete the demo is | Read-back before every save; money worked out only on the server, in exact decimals (rule 3); undo, duplicate and unusual-rate checks; idempotent saves. Each part is built against written contracts (`AGENTS.md`), and `make smoke` runs the contract check plus the backend, agent and app tests. The demo follows 15 scripted scenarios with pass marks ([`context/test-scenarios.md`](context/test-scenarios.md)) |
| 20% | **Innovation & presentation:** originality of the approach and clarity of the demo video | A voice-only counter: no forms, no typing. A live action log shows each tool step and the reply time of every turn (contract 1, `turn.latency_ms`). The owner approves a helper's sale from a push while the call waits. The 1–2 minute video is recorded live from the scenarios |
| 10% | **User Generated Content:** how well the team shares its build journey through posts, videos or write-ups, and their reach | LinkedIn build posts tagging Google Cloud, YourStory and Hack2skill, with #BuildwithGemini |
| Judges' ask | Code-switching, barge-in, a noisy counter, measured latency | Scenarios S05 and S07 (language switch), S08 (barge-in and background talk); reply time on screen for every turn, with the median and worst per run |

## Repo layout

```
app/        # A, Dhruv: Flutter counter app (LiveKit call, screens driven by contract-1 events)
agent/      # B, Niranjan: LiveKit Agents worker (Gemini 3.8 Live, tools, events)
backend/    # C, Khushbu: Ledger API (FastAPI, Cloud SQL, rules, approvals, FCM)
contracts/  # shared: agent-events (fixed), schema, sample recording, checker; seed/ (demo shop, contract 5)
context/    # shared: handoff.md (decisions, open questions, log); test-scenarios.md; architecture/ (design)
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
