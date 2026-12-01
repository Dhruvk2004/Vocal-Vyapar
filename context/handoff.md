# Handoff & Context

> Living doc. **Read before you start, append to the log when you stop.** Decisions go in the Decisions table;
> don't bury them in chat. Chat agreement doesn't count until the row exists.

## Current state

- **Phase:** prototype build. Idea shortlisted on 30 Nov 2026. Prototype + 1–2 min demo video due **6 Dec 2026, 11:59 PM IST**.
- **Repo:** boilerplate on `main`: `app/` (Flutter), `agent/` (LiveKit worker), `backend/` (FastAPI),
  `contracts/` (contract 1 fixed + sample recording), `make smoke` green.
- **Next:** everyone adds their GitHub handle in `AGENTS.md` → CP0 (contracts 2–5 merged) → all three streams in parallel.

## Background

- **Product:** Vocal Vyapar, a voice ledger and billing agent for small grocery shops (see the pitch in `AGENTS.md`).
- **Problem statement:** PS 02, Voice-Driven Agentic Workflow Automation: native-audio Gemini Live, multilingual or
  code-switched speech, tool calls, workflow visibility with latency, transaction safety, a human in the loop.
- **Judges' feedback on our idea (30 Nov):** praised the separation of LLM reasoning from maths tools, read-back
  before saving, owner push approval and the realistic ~$98/month cost. **For the prototype they want to see live
  Hindi/Tamil/Telugu code-switching and barge-in under noisy shop-counter conditions, with measured latency.**
  The demo video is built around exactly that.
- **Architecture (read these before building):**
  - `context/architecture/architecture.md`: the whole system, the nine steps, every decision card (D1–D23) with
    why / other options / push back if, the technology list, and the fixed worker → app messages.
  - `context/architecture/voice-turn.md`: one voice turn at API level: the five parts, what travels on each wire,
    one sale message by message, the rules that follow (blocking tools, save only after "haan", session limits).
  - The `.html` copies next to them have the diagrams (open in a browser). Live pages, the source of truth:
    architecture https://claude.ai/artifact/183Jn4wuyrR55W6TAWPB5G · voice turn https://claude.ai/artifact/AruZhxJHemi3FocwUkFaHz
  - UI screens (style A "Saaf Card"): https://claude.ai/artifact/MevcRBCaCPGG7t6L4zK1RX

## Async workstreams (no one waits on anyone)

| Stream | Can start immediately with | Hands off |
|---|---|---|
| A: App & Call | `contracts/fixtures/agent-events.sample.jsonl` (replay mode) | An app that plays any contract-1 recording and joins the real room |
| B: Agent worker | `python -m vv_agent.worker console` + stubbed tool answers | Contract-1 events on topic `agent-events`; tool calls per contract 2 |
| C: Ledger API | `make backend-test`, local Postgres | `/openapi.json` (contract 2), seed (contract 5), Cloud Run URL |

Contracts live in `contracts/` and `AGENTS.md`. Integration is swapping the fixture for the real worker and the
stubs for the real API, not a code merge.

## Checkpoints

- [ ] **CP0:** GitHub handles in `AGENTS.md`; contract 2 models, contract 3, contract 4 and the seed merged; keys in Secret Manager
- [ ] **CP1:** each stream runs on fixtures / stubs; `make smoke` green
- [ ] **CP2:** one real voice turn end to end: speak → Gemini → one Ledger API tool → row saved → app shows it
- [ ] **CP3:** all scenarios: sale, credit, read-back, correction, undo, owner approval, three languages, barge-in, noisy counter
- [ ] **CP4:** demo video recorded and submission sent

## Budget

$100 Google Cloud credits on Dhruv's billing account (anything above is charged to Dhruv). Estimate ≈ $98 a month
for the full setup, far less for the build week. **Dhruv tracks spend; stop and post here at 70% ($70).**
Stop the Compute Engine VM when nobody is testing. Create no resource that isn't in `AGENTS.md`.

## Decisions

| Date | Decision | By | Why |
|---|---|---|---|
| 2026-11-24 | Voice core is Gemini Live through LiveKit, not Sarvam | Dhruv | PS 02 names Gemini Live; native audio |
| 2026-11-25 | Product name Vocal Vyapar; team Net-Workers (D5) | Dhruv | Already on the slides |
| 2026-11-25 | No enterprise layer; no ADK / Gemini Enterprise app agent (D1, D2) | Dhruv | Keep the build to the counter agent |
| 2026-11-25 | FastAPI on Cloud Run + Cloud SQL PostgreSQL (D3) | Dhruv | All on Google Cloud; ledger rules in Postgres |
| 2026-11-25 | LiveKit Cloud hosts the room; worker on a Compute Engine VM (D3b, D3c) | Dhruv | Keeps service-account sign-in |
| 2026-11-25 | Flutter, Android first (D4) | Dhruv | Team skills; LiveKit Flutter SDK |
| 2026-11-25 | Owner approves a helper's rule break by FCM push; sale pending until then (D6, D6b) | Dhruv | Human in the loop |
| 2026-11-25 | Read back the total only, save on confirmation (D7) | Dhruv | Safety without slowing the counter |
| 2026-11-25 | Languages: Hindi, Hinglish, Telugu, Tamil/Tanglish, English (D8) | Dhruv | PS 02 |
| 2026-11-25 | Bill shown in the app only; WhatsApp later; UPI QR dropped (D9) | Dhruv | Scope |
| 2026-11-25 | Shopkeeper's choice per sale: voice default, one-tap for small cash sales; demo shows voice (D13b) | Dhruv | Speed at the counter |
| 2026-11-25 | Gemini 3.8 Live (D14) on Gemini Enterprise Agent Platform, service account (D15) | Dhruv + team | Enterprise-grade, no API key |
| 2026-11-25 | Blocking tools (D16); draft in worker memory via `update_draft` (D17); Gemini built-in VAD (D18) | Dhruv | Simplest correct path |
| 2026-11-25 | One Gemini session per app user, kept across customers, with compression + resumption (D19) | Dhruv | Per customer was too much |
| 2026-11-25 | Phone never calls Gemini directly (D20); no sign-in, role picked on device, one demo shop (D21) | Dhruv | Server-side control; demo scope |
| 2026-11-25 | LiveKit Agents in the worker, not Google ADK (D22) | Dhruv | ADK live is experimental |
| 2026-11-25 | All app strings in English; only speech in the shopkeeper's language; language asked once (S31) | Dhruv + team | Simple, familiar UI |
| 2026-12-01 | Work split: A app & call (Dhruv), B agent worker (Niranjan), C Ledger API (Khushbu) | Dhruv | Least dependence between people |
| 2026-12-01 | **D23: worker → app event contract v1 fixed** (`contracts/agent-events.md`): LiveKit data topic `agent-events`, 11 event types, full draft snapshots, `seq` ordering, resync on reconnect | Dhruv | App and worker can't drift; every screen state has an event behind it |
| 2026-12-01 | Repo workflow copied from the Innodata team: AGENTS.md + context/handoff.md + README.md, small PRs merged one by one | Dhruv | Worked well there |
| 2026-12-01 | **D21 updated: shop code for helpers.** A helper joins by entering the shop code the owner shares; the Ledger API checks it and returns the shop id, which goes in the join details (contract 3). Still no sign-in (no password or OTP); the owner sees the code in the app | Dhruv | A helper joins a real shop, not just a role picked on the device |
| 2026-12-01 | **D24: sign-in with Firebase Authentication** (email + password, and Continue with Google), replacing D21's "no sign-in". The owner's account is linked to the shop (the seed links it for the demo); a helper signs in and enters the shop code once, and the server stores the membership. **One account = one role in one shop**, enforced by the server (one membership row per account); the role always comes from that row, never from the phone. The token endpoint and every Ledger API route accept only signed-in users (Firebase ID token checked on the server) | Dhruv | Approvals must come from the real owner; only known users get LiveKit tokens (closes the public-endpoint risk); clean system design |
| 2026-12-01 | **D25: LiveKit token endpoint is a route in the Ledger API** (answers Q2), not its own service. Signed-in users only (D24); role and shop id come from the account's membership; the server picks the room, sets the join details (contract 3), dispatches the agent by name, grants microphone only with a short expiry, and limits requests per user. The LiveKit key and secret reach Cloud Run from Secret Manager | Dhruv + Khushbu | It reuses the Ledger API's sign-in check and membership table; one deploy, one URL, no secret on the phone |
| 2026-12-01 | Firebase app config (`google-services.json`, and any `GoogleService-Info.plist` / `firebase_options.dart`) stays out of git (gitignored); shared privately by Dhruv | Dhruv | Keeps project config out of a public repo; only people who run the app need it |

## Open questions

- **Q1 (Khushbu, CP0):** contract 2: request/response models for every tool, error shape, read endpoints for the app.
- **Q2: settled by D25** (the token endpoint is a route in the Ledger API).
- **Q3 (Dhruv + Niranjan):** contract 3: field names for role, language and shop id, how they reach the worker, how the worker is dispatched to the room.
- **Q4 (Khushbu with Dhruv + Niranjan):** contract 4: approval loop, push-token registration, and how the worker learns the owner's answer (proposal: check every 2 s).
- **Q5 (Khushbu):** contract 5: demo shop seed (customers + aliases, products + aliases, prices, limits, stock).
- **Q6 (Dhruv):** final screen list from the UI canvas, each tied to an event or API call.
- **Q7 (Dhruv):** one-tap Quick Cash in the demo, or voice only?
- **Q8 (Dhruv):** LiveKit keys, VM service account, Secret Manager set up; who gets which IAM role (Editor, no billing role).
- **Q9 (team):** region `asia-south1` for Agent Platform and Cloud Run: proposed, not confirmed.
- **Q10 (team):** prototype-stage judging criteria: check the hackathon page and update `README.md`.
- **Q11 (Dhruv, urgent):** who on the team can speak Tamil and Telugu for testing and the demo video? If nobody,
  decide: a friend records lines for us, or the demo shows Hindi plus one other language done well (judges' ask J1).
- **Q12 (team):** pass marks for the judges' asks (`AGENTS.md`, J1–J4): proposed targets are the right customer and
  total in every language, the agent stops within about half a second of a barge-in, no false interruptions from
  background talk in the noisy runs, and latency reported as median and worst per scenario. Confirm or change, then
  log them in the Decisions table.
- **Q13 (Khushbu with Dhruv, CP0):** shop code (D21 update): a code on the shop in the database design, a "check code
  → shop id + shop name" endpoint in contract 2 with a limit on wrong attempts, and the code in the seed (contract 5).
  The owner-role question is settled by D24 (the owner's account is linked to the shop).
- **Q14 (Dhruv + Khushbu):** D24: if the same account signs in on two phones with the same role, are both allowed,
  or does the newer sign-in sign the older one out?

## Log (append newest at the bottom)

```
[YYYY-MM-DD HH:MM] <name> (<role>): done: ... | next: ... | blocked on: ...
[2026-12-01 01:37] Dhruvk2004 (A): done: repo bootstrap (app/agent/backend/contracts, make smoke green), AGENTS.md, handoff, README, contract 1 fixed (D23) | next: share repo with Niranjan + Khushbu, CP0 | blocked on: teammates' GitHub handles
[2026-12-01 02:05] Dhruvk2004 (A): done: architecture + voice-turn pages added under context/architecture/ (.md to read, .html with diagrams) | next: share repo with Niranjan + Khushbu | blocked on: teammates' GitHub handles
[2026-12-01 02:38] Dhruvk2004 (A): done: AGENTS.md role tasks now cover the judges' four asks (J1 code-switching, J2 barge-in, J3 noisy counter, J4 latency) | next: test-scenarios.md, answer Q11 | blocked on: Q11 (Tamil/Telugu speakers)
[2026-12-01 16:25] Dhruvk2004 (A): done: D21 updated, helpers join with the owner's shop code (Decisions table, Q13, AGENTS.md) | next: P0 of the app plan | blocked on: Q13 (Khushbu: shop code in the database design and contract 2)
[2026-12-01 18:10] Dhruvk2004 (A): done: D24 logged, sign-in with Firebase Auth (email + password, Google), one role per account enforced by the server (Decisions, Q13, Q14, AGENTS.md) | next: P0 console setup | blocked on: Q14
[2026-12-01 19:00] Dhruvk2004 (A): done: Q2 settled as D25, token endpoint is a Ledger API route (agreed with Khushbu) | next: P0 console setup, P1 | blocked on: Q3 join details (Niranjan)
[2026-12-01 23:00] Dhruvk2004 (A): done: P0 setup: LiveKit project, keys in Secret Manager (livekit-url, livekit-api-key, livekit-api-secret) and checked with lk; Firebase in vocalvyapar with Email/Password + Google sign-in, Android app registered with debug SHA-1; google-services.json gitignored | next: teammates confirm they can read the secrets, Q11, test-scenarios.md, then P1 | blocked on: Q3, Q14
```
