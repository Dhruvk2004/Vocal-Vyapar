# Handoff & Context

> Living doc. **Read before you start, append to the log when you stop.** Decisions go in the Decisions table;
> don't bury them in chat. Chat agreement doesn't count until the row exists.

## Current state

- **Phase:** prototype build. Idea shortlisted on 30 Nov 2026. Prototype + 1–2 min demo video due **6 Dec 2026, 11:59 PM IST**.
- **Repo:** boilerplate on `main`: `app/` (Flutter), `agent/` (LiveKit worker), `backend/` (FastAPI),
  `contracts/` (contract 1 fixed + sample recording), `make smoke` green.
- **Design: closed.** Every open question and gap was settled on 2 Dec (R1–R20 below). Contracts 1, 3 and 4 are
  written; only build work is left, each piece owned by one person (`AGENTS.md`, Work split).
- **Next:** Khushbu: contract 2 + seed (CP0). Niranjan: worker joins per contract 3 + Gemini in `asia-south1`.
  Dhruv: app on the fixture, then the real room. **Team meeting Thu 3 Dec:** test together and merge.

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
| 2026-11-25 | ~~Shopkeeper's choice per sale: voice default, one-tap for small cash sales; demo shows voice (D13b)~~ **Replaced by R13 (2 Dec): voice only, no Quick Cash** | Dhruv | Speed at the counter |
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
| 2026-12-02 | **R1: join details travel as agent-dispatch metadata** `{user_id, shop_id, role, language}`, set by the token route; the worker reads `ctx.job.metadata`. The phone sends only `language` | Dhruv | Only the server sets it; the worker has role and language before Gemini opens |
| 2026-12-02 | **R2:** agent dispatch name `vocal-vyapar-agent` (`LIVEKIT_AGENT_NAME`) | Dhruv | One name for the worker and the token route |
| 2026-12-02 | **R3:** a new room for every sitting, `vv-<shop_id>-<user_id>-<6 random>` | Dhruv | LiveKit dispatches only when a room is created |
| 2026-12-02 | **R4:** `Authorization: Bearer <Firebase ID token>` on every call; `GET /me`, `POST /shops/join {code}`, `POST /livekit/token {language}` as in contract 3; shop code 6 capital letters/digits | Dhruv | One sign-in check for every route |
| 2026-12-02 | **R5:** Khushbu writes `GET /me` and the token route in `backend/`, from the full spec in `AGENTS.md` contract 3 | Dhruv | Everything in `backend/` stays with its owner |
| 2026-12-02 | **R6: leave rule.** The app leaves the room after **2 min** with no `turn` event, on background, or when leaving the counter screen; next mic tap rejoins (fresh session). Leaving discards an unsaved draft ("Discard the current sale?" when the user leaves); timer paused while an approval is pending. Worker keeps close-on-disconnect | Dhruv | No Gemini session with nobody there; no Android background-mic service |
| 2026-12-02 | **R7:** voice only during the call, plus a local mic mute; no app → worker commands (no contract 6); token has no data publishing; no language chip during the call | Dhruv | Avoids button/voice collisions in the worker; it's what the judges asked to see |
| 2026-12-02 | **R8:** contract 1, additive: optional `due` and `credit_limit` on the draft customer, from `lookup_customer`. The app never works out "due after this sale" | Dhruv | Shopkeeper sees the limit before "udhaar"; the approval scene makes sense |
| 2026-12-02 | **R9:** `latency_ms` = `turn.user_ended` → `turn.agent_started`, measured in the worker; Silero VAD only for timing if needed. Shown as "Reply time" | Dhruv | The delay the shopkeeper feels; tool times stay separate (J4) |
| 2026-12-02 | **R10:** during an approval the helper waits; expiry after **2 min** → draft discarded. Parallel next customer is production-only | Dhruv | Two live drafts is too much for 4 days |
| 2026-12-02 | **R11: approval loop** (contract 4): `POST /devices`, push `{type: approval, approval_id}`, `GET /approvals/{id}`, `POST /approvals/{id}/decision`, no reject reason, worker checks every 2 s | Dhruv | Simplest loop that works for the demo |
| 2026-12-02 | **R12:** the same account may be signed in on two phones; pushes go to every registered device | Dhruv | Each phone has its own room; no session tracking needed |
| 2026-12-02 | **R13: no Quick Cash.** Removed from the app and the plan; every sale, payment and restock is by voice. Replaces D13b | Dhruv | The audio-to-audio agent is the USP; build it fully with every edge case instead |
| 2026-12-02 | **R14:** everything in **Mumbai, `asia-south1`**: VM, Cloud Run, Cloud SQL, Gemini Live location | Dhruv | Blocking tools; one region keeps tool calls short |
| 2026-12-02 | **R15:** unclear speech is shown as a normal agent question; no extra event or screen state | Dhruv | Nothing new to build on either side |
| 2026-12-02 | **R16:** the phone's echo/noise removal stays on; LiveKit noise cancellation in the agent only if the noisy tests fail, never both | Dhruv | Double processing can hurt Gemini's audio |
| 2026-12-02 | **R17: new customers by voice.** When no customer matches, the agent asks "<name> is not in your records. New customer?"; on yes it calls the new `add_customer` tool (shop's default credit limit) and the draft customer gets `is_new: true`. A helper's credit to a new customer goes to the owner (`unknown_customer`) | Dhruv | Real counters meet new customers; small effort, owner stays in control |
| 2026-12-02 | **R18: pass marks.** Right customer and exact total in every language; stops within ~0.5 s of a barge-in; no false interruptions in noisy runs; **saves on a spoken yes in every language (haan / aamaa, sari / avunu, sare / yes…) and never on a no or anything unclear**; latency as median and worst per scenario | Dhruv + team | Answers Q12; the judges' four asks plus transaction safety |
| 2026-12-02 | **R19:** Tamil and Telugu speakers are found for testing and the video by the team; not a design question | Dhruv | Closes Q11 |
| 2026-12-02 | **R20:** Dhruv checks the prototype-stage judging criteria and updates `README.md` | Dhruv | Closes Q10 |
| 2026-12-02 | **R21: the seed links the owner by Firebase uid**, not by email. The owner account is created once in Firebase, its uid goes in the seed's owner membership row; every other account becomes a helper through the shop code. No owner sign-up or "create a shop" flow (D24 kept as is) | Dhruv | Nobody can become owner by signing up first with the owner's email |
| 2026-12-03 | **R22: navigation, as the Saaf Card canvas draws it.** Owner: bottom bar **Today · Credit · Stock** (S04, S26, S27); Today has the summary tiles, the shop-code card, Tap to Speak and today's entries ("See all" → S29). Helper: no bar, one home (S03) with the Speak mic and their own entries ("See all" → S29). Everything else opens as a page with a back arrow: entries (S29), a saved entry's bill (S23), approval from the push or the Today banner (S20), the counter from Speak / Tap to Speak, and later the customer ledger from a Credit row (S28, optional). Both homes get a header ⋮ menu: Language, Replay a recorded call, Sign out | Dhruv | Closest to the design; the owner/helper difference shows in the demo; replays stay one tap away for testing and the video |
| 2026-12-04 | **R23: names come from the person, never the seed.** `GET /me` returns `name` (null until given; a Google sign-in fills it from the Google account) and `PUT /me {name}` saves it (1–40 characters). The app asks "Your name" once after sign-in. Until then `entered_by` and an approval's `helper` read "Owner" or "Helper". The seed holds only the owner's uid (R21). Contract 3 in `AGENTS.md` updated (#36) | Dhruv | Email sign-ups carry no name; the public repo holds no personal details |
| 2026-12-04 | **R24: the worker signs in to the Ledger API** with a Google ID token of its VM's service account (audience = the Ledger API URL) plus `X-VV-User: <user_id>` from the dispatch metadata. The API acts as that user, with shop and role from the membership. `WORKER_AUTH_DEV=true` skips the token for local work only; never on Cloud Run | Dhruv + Khushbu | No new secret (D15); the worker can't claim another shop or role |
| 2026-12-04 | **R25: the tools keep no draft** (D17): each call carries the customer, items and payment; `draft_id` is only an idempotency key on `commit`, `record_payment`, `restock`. `commit` answers `saved` or `pending` (contract 4); after `pending` the worker only polls `GET /approvals/{id}`, whose `saved` field, once approved, holds what contract 1's `saved` event needs. `qty` is a whole number ≥ 1 | Dhruv + Khushbu | The draft lives in the worker; a retry after a barge-in can't save twice |
| 2026-12-04 | **R26: ledger rules.** Likely duplicate = same customer, items and total within 10 minutes (`commit` answers 409 `confirm_duplicate` until confirmed). Unusual rate = a spoken price more than 25% from the list price. A payment above the due is kept as an advance, with a warning. `undo_last` reverses the caller's own latest entry from today. Payments and restock: both roles, never held. The owner's rule breaks are warnings only. "Today" is the India day (Asia/Kolkata). Entries gain `kind` and the `expired` status | Dhruv + Khushbu | Closes Role C's Q4–Q9 and the gaps traced on 3 Dec |
| 2026-12-05 | **R27: spoken amounts may drop the paise.** Contract 2 now accepts `record_payment.amount` and an item's `unit_price` as a plain non-negative decimal with 0–2 places ("200", "200.5", "200.50"); the Ledger API makes it 2 places before any logic. Negatives, more than 2 places, exponents, commas, spaces, a ₹ sign, non-ASCII digits and JSON numbers are still 422. Everything the API sends stays exactly 2 places. Additive only: callers that already send 2 places see no change. Every 422 is logged with the refused field and error type (e.g. `body.amount:string_pattern_mismatch`), never the value | Dhruv | Gemini often sends "200": in the phone test `record_payment` got 422 four times before the model retried with "200.00" |

## Open questions

**None. All settled on 2 Dec 2026.** Where each one went:

| Q | Settled by | What's left (build work) |
|---|---|---|
| Q1 contract 2 | AGENTS.md contract 2 (tool list, `add_customer`, `due` / `credit_limit`) | Khushbu writes the models (CP0) |
| Q2 token endpoint | D25, R5 | Khushbu builds it per contract 3 |
| Q3 join details | R1–R4, AGENTS.md contract 3 | Niranjan + Khushbu build it |
| Q4 approval loop | R10–R12, AGENTS.md contract 4 | Khushbu + Niranjan + Dhruv build it |
| Q5 demo seed | — | Khushbu writes the seed, incl. shop code and default credit limit (CP0) |
| Q6 screen list | R7, R13 (voice only); the screens live in Dhruv's app plan | Dhruv |
| Q7 Quick Cash | R13: removed | — |
| Q8 keys and IAM | Done 1 Dec (LiveKit secrets in Secret Manager, teammates are Writers) | Niranjan creates the VM's service account when deploying |
| Q9 region | R14: `asia-south1` | — |
| Q10 judging criteria | R20 | Dhruv updates `README.md` |
| Q11 Tamil/Telugu speakers | R19 | Team finds speakers |
| Q12 pass marks | R18 | — |
| Q13 shop code | R4 | Khushbu |
| Q14 two phones | R12: allowed | — |

New questions found while building: add them here with an owner, and settle them in the Decisions table.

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
[2026-12-02 00:34] Dhruvk2004 (A): done: all open questions and gaps settled (R1–R20 in Decisions): contracts 3 and 4 written in AGENTS.md, contract 1 additive change (customer due, credit_limit, is_new), Quick Cash removed, region asia-south1, new-customer flow, yes/no in every language | next: build per role; team meeting Thu 3 Dec to test together and merge | blocked on: contract 2 + seed (Khushbu)
[2026-12-02 12:31] Dhruvk2004 (A): done: LiveKit secrets readable by Niranjan + Khushbu (Secret Accessor on all three); read-endpoint field list for the app's screens added to AGENTS.md contract 2; shop_code in GET /me for owners | next: P1 (app on the fixture) | blocked on: nothing (contract 2 + seed for P3)
[2026-12-02] Niranjan (B): done: worker reads and validates role and language from server-issued LiveKit dispatch metadata before opening Gemini | next: complete remaining worker integration | blocked on: contract 2 + seed for real tool wiring
[2026-12-02 18:55] Niranjan (B): done: latency clock starts at user speech end and emits `latency_ms` with `agent_started` | next: complete remaining worker integration | blocked on: contract 2 + seed for real tool wiring
[2026-12-02] Niranjan (B): done: multilingual safety prompt, in-memory full-snapshot draft, and local update_draft tool with contract tests | next: Ledger API tool wrappers after CP0 | blocked on: Contract 2 OpenAPI and seed; local LiveKit console blocked by Windows Smart App Control
[2026-12-03 16:10] Dhruvk2004 (A): done: P2 merged (#11–#19): real Firebase sign-in, contract-3 client, call room, live agent events, live counter with the leave rule; phone run on a POCO M7 Pro passed (P1 replays incl. Tamil/Telugu script, fixture through a real LiveKit room, negative events ignored, mic denied/blocked, 2-min idle leave, airplane-mode reconnect strip, old room empties, new launcher icon); R22 navigation settled | next: P3 screens on a mock shaped like contract 2 | blocked on: backend contract 2 + seed + GET /me + POST /livekit/token (Khushbu; P2's signed-out token check and all of P3 wait on it)
[2026-12-03 22:28] Dhruvk2004 (A): done: P3 merged (#20–#30): owner and helper homes with the bar and ⋮ menu (S03, S04), Credit tab (S26), Stock tab (S27), Today's entries / See all (S29), owner approval with FCM push and POST /devices (S20), a saved sale's bill (S23); all on labelled sample data, 486 app tests, smoke green, checked on a POCO M7 Pro | next: swap the samples for the Ledger API reads once contract 2 lands; customer ledger (S28) if time | blocked on: contract 2 additions from Khushbu: today summary Cash in drawer / Credit given / Credit repaid, approval_id on pending entries, approval detail JSON names, the bill read (not_found for no bill); plus seed, GET /me, POST /livekit/token
[2026-12-04 02:35] Khushbu (C): done: P0 cloud setup (Cloud Run, Cloud SQL Admin, Artifact Registry, Cloud Build APIs on; Cloud SQL vv-ledger in asia-south1; ledger-api service account; ledger-db-password secret; a $70 budget alert); P1 merged: contract 2 models for every tool and read route (#34), demo shop seed (#35), name on GET /me + PUT /me (#36), ledger schema with append-only guards and seed load/reset (#38); R23–R26 logged; CP0 C side done | next: P2: sign-in check on every route, GET /me + join, LiveKit token with dispatch, first Cloud Run deploy (LEDGER_API_URL) | blocked on: nothing; WORKER_SA_EMAIL waits for the VM service account from Niranjan
[2026-12-04 12:41] Dhruvk2004 (A): done: P4 app side merged: shared test scenarios with pass marks (#32, 15 scenarios, seed numbers match #35), signed out by the server goes back to sign-in from any page (#33), one-time "Your name" screen with PUT /me (#37), owner's approvals on the Ledger API (#39: walk-in sale with no customer, 409 already_decided from the second owner phone shows that answer), homes, bills and entries on the Ledger API (#44: times in phone time, payment and restock rows, "No answer" for an expired approval), README prototype-stage judging criteria (#46, R20); 562 app tests, smoke green; all built against contract 2 on mock servers, not yet run on a phone against the deployed API | next: phone run against the deployed Ledger API (sign-in, shop code, Your name, signed out on 401, token and room), then fixes from real worker runs (P4 PR 4) and the scenarios quiet and noisy | blocked on: POST /devices, the 8 read routes and the 10 tool routes still answer 501 (Khushbu); the worker on the VM with Gemini and the Ledger API tools (Niranjan) for real entries and approvals
[2026-12-04 12:35] Khushbu (C): done: P2 merged: sign-in check on every route, app by Firebase ID token and worker by Google ID token + `X-VV-User` (#40); `GET /me`, `PUT /me` and join by shop code with 5-wrong-in-15-min lock (#42); `POST /livekit/token`, new room per sitting, microphone-only 10-minute token with the `vocal-vyapar-agent` dispatch (#43); Ledger API live on Cloud Run with the demo shop on Cloud SQL, `LEDGER_API_URL` = https://ledger-api-266890120862.asia-south1.run.app (#45, deploy steps in `backend/README.md`) | next: P3, the 10 tools (lookups, totals, rule checks, commit, payment, restock, undo, bill) | blocked on: nothing for P3; tool calls from the VM need its service account email for `WORKER_SA_EMAIL` and `agent_name="vocal-vyapar-agent"` in the worker (Niranjan); the phone round trip needs the app on `LEDGER_API_URL` (Dhruv)
[2026-12-04 15:45] Khushbu (C): done: P3 merged, all 10 tools on the Ledger API: customer and product lookup by spoken name in Latin, Devanagari, Tamil and Telugu (#47); exact totals and `add_customer` (#50); `check_rules` with holds for a helper and warnings for the owner (#51); `commit` saves, or holds for the owner with 409 `confirm_duplicate` first, the same `draft_id` never saved twice (#52); `record_payment` with advances and `restock` (#53); `undo_last` as a reversal entry and `show_bill` (#54); live on Cloud Run (`ledger-api:316f45b`), 486 backend tests, smoke green | next: P4, the approval loop: `POST /devices`, `GET /approvals/{id}`, `POST /approvals/{id}/decision` with the FCM push; then P5, the read routes for the app's screens | blocked on: tool calls from the VM need its service account email for `WORKER_SA_EMAIL` (Niranjan); until then every tool call on Cloud Run is 401
[2026-12-04 16:25] Khushbu (C): done: P4 merged, the approval loop on the Ledger API: `POST /devices` keeps every phone's FCM token (R12); `GET /approvals/{id}` for the owner's S20 and the worker's 2-second poll (its own helper only), `expired` after 2 minutes, and once approved the `saved` result contract 1 needs; `POST /approvals/{id}/decision` saves the held sale as held, reject saves nothing, a second answer is 409 `already_decided` (#56); the owner's push on every held sale, data `{type: approval, approval_id}`, words from the ledger, 2-minute time to live, dead tokens dropped, a failed push never fails the commit (#57); live on Cloud Run (`ledger-api:25eca5a`), 515 backend tests, smoke green | next: P5, the read routes for the app's screens (today's entries and summary, credit, stock, bill) | blocked on: the two-phone approval test (S02) needs a real held sale, so `WORKER_SA_EMAIL` for the VM's service account (Niranjan); the worker's approval polling (Niranjan); the phone run against the deployed API (Dhruv)
[2026-12-04 17:54] Khushbu (C): done: P5 merged, the read routes for the app's screens: `GET /entries/today` (a helper's own, the owner's whole shop, newest first, India day; saved, undone, and held sales pending with `approval_id`, rejected or expired) and `GET /summary/today` (cash in drawer = cash sales + payments, an advance is not a due) (#59); `GET /credit`, largest due first with `over_by` and `received_today`, and `GET /stock` by name with ok / low / out (#60); `GET /entries/{entry_id}/bill`, any day's saved sale, a helper's own only, dues as they stood when it was saved (#62); live on Cloud Run (`ledger-api:224aaad`), 545 backend tests, smoke green | next: P6, the phone and the worker against the live API end to end; the customer ledger (S28, optional) only if time | blocked on: every app read needs a real Firebase token, so the first true check is Dhruv's phone run; tool calls and the two-phone approval test (S02) still need `WORKER_SA_EMAIL` (Niranjan)
[2026-12-04] Niranjan (B): done: first Ledger worker tool, lookup_customer: cached VM ID-token transport, X-VV-User auth, lifecycle events, and dispatch user/shop validation; LiveKit agent name set to vocal-vyapar-agent | next: remaining tool wrappers, starting with lookup_product | blocked on: VM service account creation and WORKER_SA_EMAIL for live Cloud Run calls; local LiveKit runtime blocked by Smart App Control
[2026-12-05 16:20] Niranjan (B): done: lookup_product wrapper for batched multilingual names with contract-bound validation and transport tests (20 agent tests green) | next: calculate_total tool wrapper | blocked on: Vertex AI access for the worker service account and WORKER_SA_EMAIL configuration before live Cloud Run calls
[2026-12-05 16:24] Niranjan (B): done: calculate_total wrapper forwards sale lines to the Ledger API and returns its exact prices and total; agent tests pass | next: check_rules tool wrapper | blocked on: worker service-account Vertex AI access and WORKER_SA_EMAIL configuration for live calls
[2026-12-05 16:25] Niranjan (B): done: check_rules wrapper forwards the complete sale and payment to the Ledger API; agent tests pass | next: commit wrapper and approval polling | blocked on: worker service-account Vertex AI access and WORKER_SA_EMAIL configuration for live calls
[2026-12-05] Niranjan (B): done: commit wrapper uses the worker draft id, handles duplicate confirmation and prevents recommit while pending; the worker polls the authenticated approval route every 2 seconds, emits terminal approval/saved events, clears the draft, and speaks the result; Google auth failures map to ledger_unavailable; 20 agent tests pass | next: add_customer tool wrapper | blocked on: Vertex AI access for the worker service account and WORKER_SA_EMAIL configuration for live calls
[2026-12-05] Niranjan (B): done: add_customer worker tool sends the trimmed spoken name to the Ledger API and the prompt copies the complete returned customer, including `is_new`, into the draft; 21 agent tests pass | next: open a small PR for this tool, then publish the already-implemented lookup_product, calculate_total and check_rules branches, and finish record_payment, restock, undo_last and show_bill | blocked on: Vertex AI access for the worker service account and WORKER_SA_EMAIL configuration for live calls
[2026-12-05] Niranjan (B): done: record_payment wrapper sends the worker draft id, customer id and spoken amount; validates the Ledger result and clears the draft after success; 21 agent tests pass | next: restock tool wrapper | blocked on: Vertex AI access for the worker service account and WORKER_SA_EMAIL configuration for live calls
[2026-12-05] Niranjan (B): done: restock wrapper validates product ids and whole-number quantities, includes the draft id, validates returned stock levels and clears the draft after success; 21 agent tests pass | next: undo_last tool wrapper | blocked on: Vertex AI access for the worker service account and WORKER_SA_EMAIL configuration for live calls
[2026-12-05] Niranjan (B): done: undo_last wrapper calls the caller-scoped endpoint, validates the undone transaction and amount, and emits the contract-1 undone event; 21 agent tests pass | next: show_bill tool wrapper | blocked on: Vertex AI access for the worker service account and WORKER_SA_EMAIL configuration for live calls
[2026-12-05] Niranjan (B): done: show_bill wrapper fetches an optional transaction's bill, validates the response, and returns Ledger values without calculation; 21 agent tests pass | next: merge the final tool PR, then validate the integrated worker | blocked on: Vertex AI access for the worker service account and WORKER_SA_EMAIL configuration for live calls
[2026-12-05 23:11] Dhruvk2004 (A): done: phone-run fixes (#64) and the web app live at https://vocalvyapar.web.app (#67) for the working prototype link; CORS for the web app on the Ledger API (#65, #66 version pins after a rollback); worker service account given Vertex AI User and `WORKER_SA_EMAIL` set on ledger-api; the worker deployed on the VM as the systemd service `vocal-vyapar-agent` (starts at boot, restarts on crash; code /opt/vocal-vyapar/repo, update with `git pull` + `systemctl restart`), first real voice sales saved end to end; spoken amounts like "200" accepted (#77, R27); worker tools now return their answer to Gemini (record_payment had looped 94 times) and fill the bill card live from tool results (agent/tool-results-live-draft, needs Niranjan's review); test scenarios rewritten as 9 demo scenarios D1–D9 | next: run D1–D9 on the phone quiet and noisy, record the demo video, submission | blocked on: worker events still missing for the video (Niranjan): `interrupted`, the agent's own transcript lines, `readback`, recordings and the latency summary
```
