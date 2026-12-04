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

Decided by Dhruv or the team, 24 Nov to 2 Dec (full reasons in `context/handoff.md`, Decisions table).
**All design questions are settled (2 Dec, R1–R20). What's left is build work, listed per role below.**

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
| Voice only | Every sale, payment and restock is spoken. **No Quick Cash / one-tap sale** (R13, replaces D13b). The only call button is a local mic mute; the app sends the agent nothing but audio (R7) | The audio-to-audio agent is the product; built fully with its edge cases |
| Region | Everything in **Mumbai, `asia-south1`**: VM, Cloud Run, Cloud SQL, Gemini Live location (R14) | Blocking tools: one region keeps every tool call short |
| Leaving the call | The app leaves the room after **2 minutes** with no `turn` event, when it goes to the background, or when the user leaves the counter screen; the next mic tap rejoins with a fresh session. Timer paused while an approval is pending (R6) | No Gemini session runs with nobody there; no Android background-mic service |
| Sign-in | Firebase Authentication: email + password and Continue with Google (D24, replaces D21's "no sign-in"). Owner's account linked to the shop; a helper signs in and enters the owner's shop code once. One account = one role in one shop, enforced by the server; the token endpoint and Ledger API accept only signed-in users | Approvals come from the real owner; only known users get LiveKit tokens |
| App text | All app strings in English; only spoken words are in the shopkeeper's language | Decided 25 Nov |
| App framework | Flutter, Android first (D4) | Dhruv's stack; LiveKit Flutter SDK |
| Worker → app events | Contract 1 below, fixed v1 (D23); customer `due`, `credit_limit`, `is_new` added 2 Dec (R8, R17) | App and worker can't drift |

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
  `record_payment`, `restock`, `show_bill`, plus **`add_customer`** (R17) (route stubs answer 501 in `backend/app/routers/tools.py`).
- `lookup_customer` returns each match's `due` and `credit_limit` as decimal strings (R8).
- C writes the request/response models there; FastAPI's `/openapi.json` **is** the contract. B writes Gemini's
  tool declarations from it. Read endpoints for the app's screens are added the same way.

**Read endpoints the app's screens need (A → C, 2 Dec).** `GET`, signed in (contract 3), always for the caller's own
shop (from the membership, never a shop id in the request). Money as decimal strings; the app shows them as sent and
adds nothing up. Paths and exact field names are Khushbu's call; these are the fields each screen shows:

| Screen | Who sees it | Fields |
|---|---|---|
| Today's entries (S03, S04, S29) | owner + helper | per entry: time, customer, items (name, qty), amount, cash/credit, entered by, status (saved, pending, rejected, undone) |
| Today summary (S04) | owner | sales today, total due, number of customers with dues |
| Bill (S23) | owner + helper | shop name, customer, time, entered by, items with qty, unit price and line total, bill total, payment, previous due, this credit, total due |
| Credit list (S26) | owner | total due, number of customers with dues, number over their limit; per customer: name, due, limit, over by, received today |
| Stock list (S27) | owner | per product: name, qty left (can be negative), reorder level, status (ok, low, out) |
| Approval detail (S20) | owner | helper's name, reason, held since, customer, limit, previous due, this credit, new due, over by, items, status (`GET /approvals/{id}`, contract 4) |
| Customer ledger (S28, optional, build last) | owner | per entry: time, type (sale, payment, undo), amount, items, entered by, approved by, running due |

The shop code for the owner's share card (S04) comes in `GET /me`, for owners only.

### 3. Join details and sign-in (C → A, C → B): **SETTLED 2 Dec (R1–R6), owner C, approvers A and B**

Every Ledger API call from the app sends `Authorization: Bearer <Firebase ID token>` (R4). The server checks it and
reads role and shop from the account's membership row (D24), never from the request.

| Route (in the Ledger API, D25) | App sends | Server returns |
|---|---|---|
| `GET /me` | nothing | `{user_id, name, role: "owner"\|"helper", shop_id, shop_name, shop_code?}` (`shop_code` for owners only; `name` always present, null until the person gives it, filled from the Google account on a Google sign-in); 404 `not_member` if the account has no shop yet (creates the user row on first call) |
| `PUT /me` | `{name}` (1–40 characters after trimming; asked once by the app when `name` is null, 4 Dec) | the same answer as `GET /me`; 422 for a blank or too-long name, 404 `not_member` |
| `POST /shops/join` | `{code}` (6 characters, capital letters and digits) | `{shop_id, shop_name, role: "helper"}`; errors `wrong_code` 404, `already_member` 409, `too_many_tries` 429 |
| `POST /livekit/token` | `{language: "hi"\|"ta"\|"te"\|"en"}` | `{url, token, room}` |

What `POST /livekit/token` does (written by Khushbu, R5):
1. Checks the ID token and loads the membership; no membership → 403 `not_member`. Limits requests per user (e.g. 10 a minute → 429).
2. Picks a **new room for every sitting**: `vv-<shop_id>-<user_id>-<6 random characters>` (R3). LiveKit dispatches an agent
   only when a room is created, so a name is never reused.
3. Builds the token with the LiveKit server SDK (`livekit-api`), key and secret from Secret Manager (`livekit-api-key`,
   `livekit-api-secret`; the URL from `livekit-url`): identity = `user_id`, grants `room_join` for that room only,
   `can_publish` (microphone) and `can_subscribe` true, **`can_publish_data` false** (R7), expiry 10 minutes.
4. Adds the agent dispatch to the token's room configuration: agent name **`vocal-vyapar-agent`** (R2, env
   `LIVEKIT_AGENT_NAME`) and metadata JSON **`{"user_id", "shop_id", "role", "language"}`** (R1). Only the server sets these.
5. Returns `{url, token, room}`. The phone holds no secret and can't change its role or shop.

What the worker does (Niranjan): registers with `agent_name="vocal-vyapar-agent"`, reads `ctx.job.metadata` as JSON when
the job starts, and builds the prompt from `role` and `language` before Gemini opens. It keeps LiveKit's default of
closing the session when the person leaves (R6).

What the app does (Dhruv): signs in, calls `GET /me`, sends the helper to the shop-code screen on `not_member`, calls
`POST /livekit/token` on the first mic tap and joins. It leaves the room after 2 minutes with no `turn` event, on
background, or when the user leaves the counter screen (asking "Discard the current sale?" first if a draft is open);
the timer pauses while an approval is pending (R6). The next mic tap gets a new token and room.

### 4. Approval loop (C ↔ B ↔ A): **SETTLED 2 Dec (R10–R12), owner C, approvers A and B**

1. **Push token:** after sign-in, and whenever FCM gives a new token, the app calls `POST /devices {fcm_token}`. An
   account may have several devices (two phones are allowed, R12); pushes go to all of them.
2. **Hold:** when `check_rules` finds a helper's rule break (`credit_over_limit`, `unusual_rate`, `unknown_customer`,
   which includes a customer added in this sale), the worker calls `commit` and the Ledger API stores the sale as
   **pending**, creates the approval and returns `{approval_id, status: "pending"}`. The worker sends the `approval` event.
3. **Push:** FCM data `{type: "approval", approval_id}` plus a short notification, e.g. "Sita: ₹90 credit to Meena didi,
   over limit by ₹40". The text comes from the Ledger API, the numbers from the ledger.
4. **Owner's answer:** tapping opens the approval screen, which loads `GET /approvals/{id}` (the held sale, reason, who
   asked) and sends `POST /approvals/{id}/decision {decision: "approve"|"reject"}`. Owner only; no reject reason. Approve
   saves the held sale; reject drops it.
5. **Worker learns it:** checks `GET /approvals/{id}` every 2 s. Approved → `saved` + `approval: approved`, spoken.
   Rejected → `approval: rejected`, draft discarded, spoken. No answer in **2 minutes** → the Ledger API marks it
   `expired`, the worker says so and discards the draft (R10).
6. **The helper waits** for the answer in the demo (R10). Serving the next customer during an approval is a
   production feature, written down, not built.

### 5. Demo shop seed (C → all): **OPEN, owner C**

Customers with spoken aliases (Sharma ji, Meena didi…), products with aliases (Parle-G…), prices, credit
limits, stock. Prompts, fixtures and the demo script use exactly these names. Planned path: `contracts/seed/`.
The owner is linked **by Firebase uid** (R21): the owner account is created once in Firebase (sign-up in the app or the
Firebase console), its uid goes in the seed's owner membership row, and nothing links by email.

## Work split

Every role can start now. **CP0 sync point:** contract 2 (C) and the seed (C) are merged before anyone codes against
each other; contracts 3 and 4 are settled above. Until then A builds against the fixture, B against
stubbed tool answers, C against its own tests.

### The judges' four asks (every role)

The shortlist feedback said: *show live Hindi/Tamil/Telugu code-switching and barge-in under noisy shop-counter
conditions, with measured latency.* The architecture already supports all four; the tasks below turn each one
into something owned and tested. Items marked **[J1]** to **[J4]** serve these asks:

- **[J1] Code-switching:** Hindi, Tamil and Telugu, including a switch in the middle of a sentence or between customers.
- **[J2] Barge-in:** the shopkeeper cuts the agent off and it stops at once, without being cut off by background talk.
- **[J3] Noisy counter:** everything above still works with real shop noise; unclear speech is asked again, never guessed.
- **Confirmation:** the agent saves only on a clear yes in the shopkeeper's language, and never on a no or anything unclear (R18).
- **[J4] Measured latency:** reply time for every turn, on screen and summarised (median and worst) for the video.

Shared test script: `context/test-scenarios.md` (owner A, B and C add their cases by PR). 10–15 fixed scenarios,
each run **quiet and with shop noise played from a speaker**, by everyone, every build day.

**Pass marks (R18, agreed 2 Dec):**
- the right customer and the exact total in every language
- the agent stops within about 0.5 s of a barge-in
- no false interruptions from background talk in the noisy runs
- saves on a spoken yes in every language and never on a no or an unclear answer. Examples the prompt and tests use:
  - yes: Hindi *haan, haanji, theek hai, kar do, likh do*; Tamil *aamaa, sari*; Telugu *avunu, sare*; English *yes, ok, done*
  - no: Hindi *nahi, mat karo, ruko*; Tamil *illa, vendaam*; Telugu *ledu, vaddu*; English *no, wait, cancel*
- latency reported as median and worst per scenario, quiet vs noisy

### A: App & Call (`app/`), Dhruv
- [x] LiveKit Cloud project; keys in Secret Manager / `.env` (never in the app)
- [x] Firebase Auth (email + password, Google), Android app registered with the debug SHA-1
- [ ] Sign-in (D24): email + password and Continue with Google via Firebase Auth (SHA-1 of debug and release keys in
      Firebase); sign-up; helper shop-code entry; signed-out and wrong-role states; the Firebase ID token sent on every
      Ledger API and token request; the role shown always comes from the server
- [ ] Join per contract 3: `GET /me`, shop-code screen, `POST /livekit/token {language}` on the first mic tap, mic on, echo cancellation and noise suppression switched on in `livekit_client` audio capture **[J2][J3]**
- [ ] Event replay mode: plays `contracts/fixtures/agent-events.sample.jsonl` so every screen is built before the worker exists
- [ ] Screen list: each screen names the contract-1 event or Ledger API call behind it; nothing else is built
- [ ] Language picker (S31); sent as `language` to the token route. The pick is only the agent's starting language: the
      app must not block or reset when the shopkeeper switches language mid-conversation **[J1]**
- [ ] Transcript shows Devanagari, Tamil and Telugu script and mixed lines correctly (font check on a real phone) **[J1]**
- [ ] Barge-in on screen: on `interrupted`, stop the speaking state at once and mark the last agent line as cut off **[J2]**
- [ ] Reply time on screen for every turn from `turn.latency_ms`, plus each tool's `ms` in the action log **[J4]**
- [ ] Unclear speech (R15): shown as a normal agent question in the transcript; no extra state or event **[J3]**
- [ ] Leave rule (R6): 2 minutes with no `turn` event, app in background, or leaving the counter screen → leave the room;
      "Discard the current sale?" first when the user leaves with a draft open; timer paused while an approval is pending
- [ ] Call controls (R7): voice only, plus a local mic mute. No Quick Cash, no Yes/No/Discard buttons, no language chip during the call
- [ ] Bill card shows the customer's `due` and `credit_limit` from the draft, and a "New customer" tag when `is_new` (R8, R17)
- [ ] Owner phone (contract 4): `POST /devices` after sign-in and on token refresh; the push opens the approval screen;
      Approve / Reject; the helper's screen shows "Waiting for owner" until the `approval` event changes
- [ ] Read-only screens (dues, stock, bill) from Ledger API read endpoints
- [ ] `context/test-scenarios.md`: first draft of the scenario list (languages, barge-in, noise, approval, undo,
      new customer, yes/no in every language) **[J1–J4]**
- [x] Prototype-stage judging criteria: check the hackathon page and update `README.md` (R20)
- [ ] Shop-noise audio for testing and the video (a real counter recording or a noise track played from a speaker) **[J3]**
- [ ] Demo video, 1–2 min, recorded live, not staged: a sale in Hindi, a switch to Tamil or Telugu, a barge-in during
      the read-back, shop noise playing throughout, reply times visible on screen **[J1–J4]**
- **Done when:** `make app-test` is green, and on a real Android phone the app completes the sample sale against the
  real worker, showing every event type in the fixture, and every scenario in `context/test-scenarios.md` passes
  on screen, quiet and with noise.

### B: Agent worker (`agent/`), Niranjan
- [ ] Gemini 3.8 Live on Agent Platform with the VM's service account (`vertexai=True`), location `asia-south1` (R14)
- [ ] Join (contract 3): register as `vocal-vyapar-agent`; read `role` and `language` from `ctx.job.metadata`; keep the
      default close-on-disconnect (R6)
- [ ] Prompt: languages, one question per missing detail, read-back, never compute a number
- [ ] Confirmation (R18): save only on a clear yes in the shopkeeper's language (examples in the pass marks above);
      on a no, ask what to change; on anything unclear, ask again
- [ ] New customer (R17): when `lookup_customer` finds no match (after asking between close matches), ask
      "<name> is not in your records. New customer?"; on yes call `add_customer` and set `is_new: true` in the draft.
      A helper's credit to a new customer goes to the owner (`unknown_customer`)
- [ ] Draft customer carries `due` and `credit_limit` from `lookup_customer` (R8)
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
- [ ] Noise (R16): the phone's echo and noise removal stays on; add LiveKit's noise cancellation in the agent only if
      the noisy tests fail, never both **[J3]**
- [ ] Latency (R9): `latency_ms` = `turn.user_ended` → `turn.agent_started`, measured in the worker, on every
      `agent_started`. If the worker doesn't get Gemini's end-of-speech moment, add LiveKit's Silero VAD for timing only **[J4]**
- [ ] Record every session's events to `recordings/<session_id>.jsonl` (gitignored), so any run can be checked with
      `contracts/check_events.py` and summarised **[J4]**
- [ ] Latency summary script: from the recordings, median and worst `latency_ms` and tool `ms` per scenario, quiet vs
      noisy, for the video and submission **[J4]**
- [ ] D19: context compression + session resumption after GoAway; `resync` after every reconnect
- [ ] Approval wait per contract 4: check every 2 s, 2-minute expiry, speak the result
- [ ] Deploy on the Compute Engine VM
- [ ] Day-1 measurements: first-audio latency, blocking tools on Agent Platform, VAD with counter noise,
      Hindi/Tamil/Telugu switching **[J1–J4]**
- **Done when:** `make agent-test` is green, `python -m vv_agent.worker console` completes the sample sale against
  the Ledger API, a recording of its events passes `python3 contracts/check_events.py <recording.jsonl>`, and the
  latency summary covers every scenario in `context/test-scenarios.md`, quiet and noisy.

### C: Ledger API (`backend/`), Khushbu
- [ ] Contract 2: request/response models for every tool, including `add_customer` and `due` / `credit_limit` in
      `lookup_customer` (gate CP0)
- [ ] Contract 5: demo shop seed
- [ ] Seed aliases in every demo language: each customer and product has its Hindi, Tamil and Telugu spoken forms and
      common English or romanised spellings (e.g. "Parle-G", "parle ji") **[J1]**
- [ ] Lookups match spoken names tolerantly (case, spacing, small spelling differences) and return several matches
      when unsure, so the agent asks instead of guessing **[J1][J3]**
- [ ] Cloud SQL schema: append-only master transactions, derived stock and credit ledgers, reversal entries for undo
- [ ] Shop code (contract 3): 6 characters, capital letters and digits, on the shop and in the seed; `POST /shops/join`
      with a limit on wrong attempts (429)
- [ ] Sign-in (D24): users and shop memberships in the schema with **one membership per account** (one role, one shop);
      the owner's account linked to the demo shop in the seed by its Firebase uid (R21); every route and the token endpoint check the Firebase ID
      token and read role and shop from the membership, never from the request
- [ ] `GET /me` and **`POST /livekit/token`** exactly as contract 3 describes (R5): new room per sitting, agent dispatch
      with metadata, microphone only, 10-minute expiry, per-user limit, LiveKit secrets from Secret Manager
- [ ] `add_customer` (R17): creates the customer with the shop's default credit limit (in the seed); returns `{id, name,
      due: "0.00", credit_limit}`. A helper's credit to a customer added in this sale → `unknown_customer` approval
- [ ] Exact maths with `app/money.py` (Decimal, half-up to paise)
- [ ] Rules: credit limit, low stock (warn then allow), likely duplicate (ask before saving), unusual rate, unknown customer
- [ ] Tool response time: every tool answers fast enough not to add a noticeable delay to the agent's reply; log each
      request's time so B's latency summary can separate tool time from Gemini time **[J4]**
- [ ] Approvals + FCM push (contract 4): `POST /devices`, pending sale on `commit`, push to every owner device,
      `GET /approvals/{id}`, `POST /approvals/{id}/decision`, expiry after 2 minutes
- [ ] Read endpoints for the app's screens
- [ ] Cloud SQL and Cloud Run in `asia-south1` (R14). Deploy to Cloud Run (keep one instance warm during testing and the video, so a cold start never shows up as latency) **[J4]**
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
