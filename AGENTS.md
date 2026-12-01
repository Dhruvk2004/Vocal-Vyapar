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
| Sign-in | Firebase Authentication: email + password and Continue with Google (D24, replaces D21's "no sign-in"). Owner's account linked to the shop; a helper signs in and enters the owner's shop code once. One account = one role in one shop, enforced by the server; the token endpoint and Ledger API accept only signed-in users | Approvals come from the real owner; only known users get LiveKit tokens |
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

What the app passes when it joins so the worker knows **role**, **language** (screen S31) and **shop id**. Role and shop id
are set by the server from the signed-in account's membership (D24), never taken from the phone;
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

### The judges' four asks (every role)

The shortlist feedback said: *show live Hindi/Tamil/Telugu code-switching and barge-in under noisy shop-counter
conditions, with measured latency.* The architecture already supports all four; the tasks below turn each one
into something owned and tested. Items marked **[J1]** to **[J4]** serve these asks:

- **[J1] Code-switching:** Hindi, Tamil and Telugu, including a switch in the middle of a sentence or between customers.
- **[J2] Barge-in:** the shopkeeper cuts the agent off and it stops at once, without being cut off by background talk.
- **[J3] Noisy counter:** everything above still works with real shop noise; unclear speech is asked again, never guessed.
- **[J4] Measured latency:** reply time for every turn, on screen and summarised (median and worst) for the video.

Shared test script: `context/test-scenarios.md` (owner A, B and C add their cases by PR). 10–15 fixed scenarios,
each run **quiet and with shop noise played from a speaker**, by everyone, every build day. The pass marks below are
targets proposed for the team to confirm in the handoff Decisions table.

### A: App & Call (`app/`), Dhruv
- [ ] LiveKit Cloud project; keys in Secret Manager / `.env` (never in the app)
- [ ] Short-lived room token: a route in the Ledger API (D25); changes to `backend/` go by PR with Khushbu's approval
- [ ] Sign-in (D24): email + password and Continue with Google via Firebase Auth (SHA-1 of debug and release keys in
      Firebase); sign-up; helper shop-code entry; signed-out and wrong-role states; the Firebase ID token sent on every
      Ledger API and token request; the role shown always comes from the server
- [ ] Join the room, mic on, echo cancellation and noise suppression switched on in `livekit_client` audio capture **[J2][J3]**
- [ ] Event replay mode: plays `contracts/fixtures/agent-events.sample.jsonl` so every screen is built before the worker exists
- [ ] Screen list: each screen names the contract-1 event or Ledger API call behind it; nothing else is built
- [ ] Language picker (S31); passed per contract 3. The pick is only the agent's starting language: the
      app must not block or reset when the shopkeeper switches language mid-conversation **[J1]**
- [ ] Transcript shows Devanagari, Tamil and Telugu script and mixed lines correctly (font check on a real phone) **[J1]**
- [ ] Barge-in on screen: on `interrupted`, stop the speaking state at once and mark the last agent line as cut off **[J2]**
- [ ] Reply time on screen for every turn from `turn.latency_ms`, plus each tool's `ms` in the action log **[J4]**
- [ ] Unclear speech (screen S15): agree with B how the app knows the agent is re-asking; if it needs its own state,
      propose an additive contract-1 change (rule 7). No screen state without an event **[J3]**
- [ ] Owner phone: receives the push, Approve / Reject per contract 4
- [ ] Read-only screens (dues, stock, bill) from Ledger API read endpoints
- [ ] `context/test-scenarios.md`: first draft of the scenario list (languages, barge-in, noise, approval, undo) **[J1–J4]**
- [ ] Shop-noise audio for testing and the video (a real counter recording or a noise track played from a speaker) **[J3]**
- [ ] Demo video, 1–2 min, recorded live, not staged: a sale in Hindi, a switch to Tamil or Telugu, a barge-in during
      the read-back, shop noise playing throughout, reply times visible on screen **[J1–J4]**
- **Done when:** `make app-test` is green, and on a real Android phone the app completes the sample sale against the
  real worker, showing every event type in the fixture, and every scenario in `context/test-scenarios.md` passes
  on screen, quiet and with noise.

### B: Agent worker (`agent/`), Niranjan
- [ ] Gemini 3.8 Live on Agent Platform with the VM's service account (`vertexai=True`)
- [ ] Prompt: languages, one question per missing detail, read-back, never compute a number
- [ ] Prompt for code-switching: answer in the language the shopkeeper is speaking now, follow a switch mid-sentence
      or between customers, keep numbers and product names exact whatever the language **[J1]**
- [ ] Check customer and product names heard in Tamil and Telugu reach the lookup tools in a form the seed aliases
      match (with C) **[J1]**
- [ ] Tool wrappers (`@function_tool`) calling the Ledger API per contract 2; `update_draft` in memory
- [ ] Every contract-1 event through `EventEmitter`
- [ ] Barge-in: `interrupted` at once; playback stops; a cancelled `commit` is never run **[J2]**
- [ ] False interruptions: background talk or noise must not cut the agent off; handle LiveKit's false-interruption
      event and tune Gemini's start-of-speech sensitivity (`realtime_input_config`) **[J2][J3]**
- [ ] Pause detection (D18): tune Gemini's end-of-speech sensitivity and silence length with shop noise playing, so
      the shopkeeper isn't cut off mid-sentence **[J3]**
- [ ] Unclear speech: when Gemini isn't sure what it heard (noise, half a word), it asks again and never guesses a
      customer, item, quantity or amount; agree with A how the app shows it **[J3]**
- [ ] Server-side noise removal: check whether LiveKit's noise cancellation for agents helps Gemini's audio, and its
      cost, then propose it in the Decisions table or drop it **[J3]**
- [ ] Latency: confirm on day 1 where "end of user speech" comes from when Gemini does the pause detection, then send
      `latency_ms` (end of user speech → first agent audio) on every `agent_started` **[J4]**
- [ ] Record every session's events to `recordings/<session_id>.jsonl` (gitignored), so any run can be checked with
      `contracts/check_events.py` and summarised **[J4]**
- [ ] Latency summary script: from the recordings, median and worst `latency_ms` and tool `ms` per scenario, quiet vs
      noisy, for the video and submission **[J4]**
- [ ] D19: context compression + session resumption after GoAway; `resync` after every reconnect
- [ ] Approval wait per contract 4
- [ ] Deploy on the Compute Engine VM
- [ ] Day-1 measurements: first-audio latency, blocking tools on Agent Platform, VAD with counter noise,
      Hindi/Tamil/Telugu switching **[J1–J4]**
- **Done when:** `make agent-test` is green, `python -m vv_agent.worker console` completes the sample sale against
  the Ledger API, a recording of its events passes `python3 contracts/check_events.py <recording.jsonl>`, and the
  latency summary covers every scenario in `context/test-scenarios.md`, quiet and noisy.

### C: Ledger API (`backend/`), Khushbu
- [ ] Contract 2: request/response models for every tool (gate CP0)
- [ ] Contract 5: demo shop seed
- [ ] Seed aliases in every demo language: each customer and product has its Hindi, Tamil and Telugu spoken forms and
      common English or romanised spellings (e.g. "Parle-G", "parle ji") **[J1]**
- [ ] Lookups match spoken names tolerantly (case, spacing, small spelling differences) and return several matches
      when unsure, so the agent asks instead of guessing **[J1][J3]**
- [ ] Cloud SQL schema: append-only master transactions, derived stock and credit ledgers, reversal entries for undo
- [ ] Shop code (D21 update, Q13): a code on the shop, a "check code → shop id + shop name" endpoint with a limit on
      wrong attempts, and the code in the seed
- [ ] Sign-in (D24): users and shop memberships in the schema with **one membership per account** (one role, one shop);
      the owner's account linked to the demo shop in the seed; every route and the token endpoint check the Firebase ID
      token and read role and shop from the membership, never from the request
- [ ] Exact maths with `app/money.py` (Decimal, half-up to paise)
- [ ] Rules: credit limit, low stock (warn then allow), likely duplicate (ask before saving), unusual rate, unknown customer
- [ ] Tool response time: every tool answers fast enough not to add a noticeable delay to the agent's reply; log each
      request's time so B's latency summary can separate tool time from Gemini time **[J4]**
- [ ] Approvals + FCM push to the owner device (contract 4)
- [ ] Read endpoints for the app's screens
- [ ] Deploy to Cloud Run (keep one instance warm during testing and the video, so a cold start never shows up as latency) **[J4]**
- **Done when:** `make backend-test` is green, `curl -X POST $LEDGER_API_URL/tools/calculate_total` with the
  seed's sample sale returns the exact total, `lookup_customer` and `lookup_product` find every seed alias in all
  three languages, and the Cloud Run `/health` returns `{"status": "ok"}`.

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
