# AGENTS.md: team, ownership and working rules

> Read this first, whether you're a person or a coding agent (Claude Code, Codex, Gemini CLI, Cursor).
> **Project (locked):** *Vocal Vyapar*, a voice ledger and billing agent for small grocery shops, team
> **Net-Workers**, Build with Google Gemini hackathon, PS 02 (Voice-Driven Agentic Workflow Automation).
> Shortlisted for the prototype stage. Background, decisions and the live log: `context/handoff.md`.
> How the system works, every decision with its reasons: `context/architecture/architecture.md` and
> `context/architecture/voice-turn.md`.

## The one-paragraph pitch

The shopkeeper or helper says a sale, like "Meena didi, 2 water bottle aur Parle-G, udhaar mein", in Hindi,
Tamil, Telugu, English or a mix. Gemini 3.8 Live listens to the audio itself, asks one short question per
missing detail, and calls our deterministic Ledger API tools for every customer, price, total and rule check.
It reads the total back, saves only on "haan", and sends a helper's risky entry (such as credit over the
limit) to the owner's phone for Approve or Reject. The app shows every step with its reply time.
**Every number comes from a tool, never from the model.**

## Team & ownership

Roster: **put your GitHub handle in the table and push.**

| Role | Owner | GitHub | Owns (only you edit these) | Delivers |
|---|---|---|---|---|
| **A: App & Call** | Dhruv | `Dhruvk2004` | `app/` | Flutter counter app, LiveKit Cloud project, room token, mic/call, every screen state from contract 1, owner Approve/Reject, demo video |
| **B: Agent worker** | Niranjan | `<github-handle>` | `agent/` | Gemini 3.8 Live session, prompt, tool wrappers, draft, read-back, languages, barge-in, latency, contract-1 events, VM deploy |
| **C: Ledger API** | Khushbu | `<github-handle>` | `backend/` | FastAPI + Cloud SQL, exact maths, rule checks, save/undo, approvals + FCM push, demo shop seed, Cloud Run deploy |

Shared (edit by PR, tag the owners): `contracts/`, `Makefile`, `README.md`, `AGENTS.md`, `context/`, `.env.example`.
A contract file belongs to its producer **and** consumer: a change needs both to approve.

## Locked technical decisions

Decided by Dhruv or the team, 24 Nov to 1 Dec (full reasons in `context/handoff.md`, Decisions table).

| Topic | Decision | Why |
|---|---|---|
| Voice model | Gemini 3.8 Live, native audio in and out (D14) | One model hears, reasons and speaks; 3.1 Flash Live only if latency is too slow |
| Where Gemini runs | Gemini Enterprise Agent Platform, worker signs in with a service account, **no API key anywhere** (D15) | Enterprise-grade; same model as the Developer API |
| Call path | App → LiveKit Cloud room → agent worker → Gemini. The phone never calls Gemini directly (D3b, D20) | Keys, rules, tool calls and audit stay on the server; echo/noise removal on the phone |
| Agent framework | LiveKit Agents (Python), not Google ADK (D22) | ADK live is experimental; LiveKit Agents runs the Gemini Live session natively |
| Worker host | Compute Engine VM (D3c) | Long-lived audio connections; keeps service-account sign-in |
| Gemini session | One session per app user, kept open across customers; context compression + resumption after GoAway; draft cleared between customers (D19) | A session per customer was too much |
| End of speech | Gemini's built-in voice activity detection, pause tuned with real counter noise (D18) | No extra turn-detector model |
| Half-finished sale | In the worker's memory via an `update_draft` tool, no Redis (D17) | Survives interruptions and reconnects; app shows it live |
| Tools | Blocking; thin wrappers in the worker, real logic in the Ledger API (D16, D22) | The model never calculates and never writes to the database |
| Ledger | FastAPI on Cloud Run + Cloud SQL PostgreSQL; append-only master transactions; derived stock and credit ledgers; undo = reversal entry (D3) | Exact, auditable, all on Google Cloud |
| Money | `Decimal` in Python, 2-place decimal **string** on every wire (`"90.00"`); never float | Exact totals |
| Read-back | Total only, save on confirmation (D7) | Transaction safety without slowing the counter |
| Owner approval | Helper's rule break → sale held pending → FCM push in the owner's app with Approve / Reject (D6, D6b) | PS 02 asks for a human in the loop |
| Languages | Hindi, Hinglish, Tamil/Tanglish, Telugu, English; picked once in the app and passed to the agent (D8) | PS 02 + judges' feedback |
| Bill | Shown in the app only: this sale plus the customer's total dues. No UPI QR, no WhatsApp in the demo (D9) | Scope |
| Sign-in | None for the demo: role (owner / helper) picked on the device, one demo shop (D21) | Demo of the system, not account plumbing |
| App text | All app strings in English; only spoken words are in the shopkeeper's language | Decided 25 Nov |
| App framework | Flutter, Android first (D4) | Dhruv's stack; LiveKit Flutter SDK |
| Worker → app events | Contract 1 below, fixed v1 (D23) | App and worker can't drift |

## Contracts (v1). Code against these, not against each other

### 1. Agent events (B → A): `contracts/agent-events.md`. **FIXED**

- LiveKit **data messages**, reliable, **topic `agent-events`**, one JSON event per message.
- Envelope: `{v: 1, type, seq, ts, session_id, turn_id, data}`. `seq` goes up by 1 per session; the app ignores
  anything not newer.
- 11 types: `session`, `transcript`, `turn` (with `latency_ms` on `agent_started`), `tool`, `draft`,
  `readback`, `saved`, `approval`, `interrupted`, `undone`, `error`.
- `draft` is always the **full snapshot** (or `null` after save/discard) and replaces the bill card.
- On every (re)join or GoAway resume the worker re-sends `session`, the current `draft`, and any pending `approval`.
- The app shows only what these events say; the worker sends nothing else on this topic.
- Machine check: `contracts/agent-events.schema.json`. Full example sale: `contracts/fixtures/agent-events.sample.jsonl`.
  Check any recording: `python3 contracts/check_events.py <file.jsonl>`.
- Built only through `agent/vv_agent/events.py` (B) and parsed only through `app/lib/contracts/agent_event.dart` (A).

### 2. Ledger API tools (C → B, read endpoints C → A): **TO WRITE, owner C, gate CP0**

- Fixed now: HTTPS + JSON, `POST /tools/<name>`, money as decimal strings, tool names
  `lookup_customer`, `lookup_product`, `calculate_total`, `check_rules`, `commit`, `undo_last`,
  `record_payment`, `restock`, `show_bill` (route stubs answer 501 in `backend/app/routers/tools.py`).
- C writes the request/response models there; FastAPI's `/openapi.json` **is** the contract. B writes Gemini's
  tool declarations from it. Read endpoints for the app's screens are added the same way.

### 3. Join details (A → B): **OPEN, owner A, approver B**

What the app passes when it joins so the worker knows **role**, **language** (screen S31) and **shop id**,
how it travels (token / participant attributes), and how the worker is dispatched to the room.

### 4. Approval loop (C ↔ B ↔ A): **OPEN, owner C, approvers A and B**

How a pending sale is created, how the app registers the owner phone's push token, what Approve / Reject
calls, and **how the worker learns the answer** so it can speak it and send the `approval` event.
Proposal on the table: the worker checks the approval status every 2 s while waiting.

### 5. Demo shop seed (C → all): **OPEN, owner C**

Customers with spoken aliases (Sharma ji, Meena didi…), products with aliases (Parle-G…), prices, credit
limits, stock. Prompts, fixtures and the demo script use exactly these names. Planned path: `contracts/seed/`.

## Work split

Every role can start now. **CP0 sync point:** contract 2 (C), contracts 3 and 4 (A + B + C) and the seed (C)
are merged before anyone codes against each other. Until then A builds against the fixture, B against
stubbed tool answers, C against its own tests.

### A: App & Call (`app/`), Dhruv
- [ ] LiveKit Cloud project; keys in Secret Manager / `.env` (never in the app)
- [ ] Short-lived room token endpoint (where it lives: open question Q2)
- [ ] Join the room, mic on, echo and noise removal on (`livekit_client`)
- [ ] Event replay mode: plays `contracts/fixtures/agent-events.sample.jsonl` so every screen is built before the worker exists
- [ ] Screen list: each screen names the contract-1 event or Ledger API call behind it; nothing else is built
- [ ] Language picker (S31) and role picker; passed per contract 3
- [ ] Owner phone: receives the push, Approve / Reject per contract 4
- [ ] Read-only screens (dues, stock, bill) from Ledger API read endpoints
- [ ] Demo video, 1–2 min: code-switching, barge-in, noisy counter, reply time on screen
- **Done when:** `make app-test` is green, and on a real Android phone the app completes the sample sale
  against the real worker, showing every event type in the fixture.

### B: Agent worker (`agent/`), Niranjan
- [ ] Gemini 3.8 Live on Agent Platform with the VM's service account (`vertexai=True`)
- [ ] Prompt: languages, one question per missing detail, read-back, never compute a number
- [ ] Tool wrappers (`@function_tool`) calling the Ledger API per contract 2; `update_draft` in memory
- [ ] Every contract-1 event through `EventEmitter`, including `latency_ms` (end of user speech → first agent audio)
- [ ] Barge-in: `interrupted` at once; a cancelled `commit` is never run
- [ ] D19: context compression + session resumption after GoAway; `resync` after every reconnect
- [ ] Approval wait per contract 4
- [ ] Deploy on the Compute Engine VM
- [ ] Measure: first-audio latency, blocking tools on Agent Platform, VAD pause with counter noise, Hindi/Tamil/Telugu code-switching
- **Done when:** `make agent-test` is green, `python -m vv_agent.worker console` completes the sample sale against
  the Ledger API, and a recording of its events passes `python3 contracts/check_events.py <recording.jsonl>`.

### C: Ledger API (`backend/`), Khushbu
- [ ] Contract 2: request/response models for every tool (gate CP0)
- [ ] Contract 5: demo shop seed
- [ ] Cloud SQL schema: append-only master transactions, derived stock and credit ledgers, reversal entries for undo
- [ ] Exact maths with `app/money.py` (Decimal, half-up to paise)
- [ ] Rules: credit limit, low stock (warn then allow), likely duplicate (ask before saving), unusual rate, unknown customer
- [ ] Approvals + FCM push to the owner device (contract 4)
- [ ] Read endpoints for the app's screens
- [ ] Deploy to Cloud Run
- **Done when:** `make backend-test` is green, `curl -X POST $LEDGER_API_URL/tools/calculate_total` with the
  seed's sample sale returns the exact total, and the Cloud Run `/health` returns `{"status": "ok"}`.

## Working rules

1. **Small PRs, one at a time.** One small piece of work per PR (one screen, one tool, one endpoint), never a
   whole feature at once. Branch `<area>/<short-desc>` with area `app`, `agent`, `backend` or `contracts`
   (e.g. `app/event-replay`, `backend/calculate-total`). Every PR is reviewed and merged into `main` one by one;
   rebase on `main` before merging. You may merge your own PR inside your own folder once it's reviewed.
   Shared files need one approval from each owner they affect.
2. **`make smoke` must pass before merging:** contract check → backend tests → agent tests → app tests.
3. **Money is exact:** `Decimal` in Python, decimal strings on every wire, never float. The app never calculates money.
4. **Every number comes from the Ledger API, never from the model.** No price, total or balance may be produced
   by Gemini or typed into a prompt.
5. **Secrets:** keys live in `.env` (gitignored) or Secret Manager. Never commit keys, never paste them in chat,
   issues or PRs. No Gemini API key exists in this project.
6. **Generated data** (recordings, local DB dumps) is gitignored. Commit code + fixtures + seed only.
7. **Contract changes:** one PR that edits the contract file + its schema/fixture + this file together, tags all
   owners of that contract, additive only (new optional fields or new types). Log it in the handoff Decisions table.
8. **Async updates:** at the end of each work block, append one line to the log in `context/handoff.md`
   (done / next / blocked on). Read it before you start.

## For coding agents

- Stay inside your role's folder unless the task says otherwise.
- Read `context/handoff.md` before acting. It holds the current decisions, open questions and log.
- Read `context/architecture/architecture.md` and `context/architecture/voice-turn.md` for how the system works.
  If they disagree with `AGENTS.md` or `contracts/`, those two win; raise it in the handoff Open questions.
- Code against `contracts/`, never against another role's code.
- Run `make smoke` before proposing a commit.
- Never let a model produce a price, total, balance or ledger entry, and never "fix" one by asking a model.
- Never add, read or print secrets.
