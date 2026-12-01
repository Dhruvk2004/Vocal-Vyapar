<!-- Generated from the team's Claude artifact. The live page is the source of truth: https://claude.ai/artifact/183Jn4wuyrR55W6TAWPB5G (version v18). Diagrams are in the .html copy next to this file. -->

Build with Gemini · PS 02 · Team Net-Workers

> **Updates since this page (2 Dec 2026). Where they disagree, these win:**
> - **Sign-in (D24)** replaces D21's "no sign-in": Firebase Auth, one role in one shop per account; helpers join with the owner's shop code.
> - **Token route (D25)** is in the Ledger API; join details, room and agent dispatch are in `AGENTS.md` contract 3.
> - **No Quick Cash (R13)** replaces D13b: every sale is spoken. Ignore the one-tap sale and quick-sale button below.
> - **Region (R14):** everything in `asia-south1` (Mumbai).
> - **New customers (R17)** can be added by voice with `add_customer`; a helper's credit to one goes to the owner.
> - All of R1–R20: `context/handoff.md`, Decisions table.


# Vocal Vyapar: one spoken sale, from the counter to the ledger

This is the system as Dhruv and the team have decided it so far. Solid boxes are decided; grey dashed boxes are
planned for later. Nothing undecided has been filled in.

\*[Architecture diagram: see the .html copy next to this file, or the live page]\*

## The nine steps

Numbers match the blue circles in the diagram. Each step shows where it comes from.

1. 1

   ### Shopkeeper or helper speaks the sale

   In Hindi, Hinglish, Telugu, Tamil or English, often mixed, at a busy counter: “Sharma ji ka 2 water bottle, udhaar mein likh do”.

   [Dhruv's plan, 22 Nov notes]  [Decided by Dhruv]
2. 2

   ### Audio goes to a LiveKit room

   The LiveKit SDK inside the app removes echo and background noise on the phone, then WebRTC carries the audio to the LiveKit room and back.

   [Decided by Dhruv]
3. 3

   ### Agent worker bridges to Gemini Live API

   Native audio in, audio out. Gemini Live runs on Google's Gemini Enterprise Agent Platform in our Cloud project, and the worker signs in with a service account. LiveKit Cloud hosts the room and the worker runs on a Compute Engine VM (D3b, D3c).

   [Decided by Dhruv]  [Decided by team]
4. 4

   ### Gemini fills the transaction draft

   Intent, customer, items, rate, paid or udhaar, bill wanted. For each missing detail it asks one short question by voice: “Sharma ji ne 20 rupaye de diye ya udhaar?”

   [Dhruv's plan, 22 Nov notes]
5. 5

   ### Gemini calls deterministic tools

   Customer and product lookup by spoken alias and total in exact decimals. Rule checks: low stock is warned by voice then allowed; a likely duplicate is asked about before saving. The worker holds a thin wrapper per tool; the real logic runs in the Ledger API on Cloud Run (D22).

   [Dhruv's plan, 22 Nov notes]  [Decided by Dhruv]
6. 6

   ### Rule breaks go to the owner

   When a helper's entry has credit over limit, an unusual rate or an unknown customer, the sale waits as pending and the owner gets a push notification in the app with Approve and Reject (D6b).

   [Decided by Dhruv]  [PS 02 requires]
7. 7

   ### Read back the total, then save

   “Sharma ji, ₹20 udhaar, theek hai?” On “haan” the sale is written to master transactions in Cloud SQL, which update the stock and udhaar ledgers.

   [Dhruv's plan, 22 Nov notes]  [Decided by Dhruv]
8. 8

   ### Bill only when the customer asks

   A kachcha bill (this sale plus the customer's total dues) is shown on the counter app. WhatsApp delivery is for later.

   [Dhruv's plan, 22 Nov notes]  [Decided by Dhruv]
9. 9

   ### Agent confirms, app shows every step

   The result is spoken back, and the app lists every tool call, question, approval and the latency of each turn.

   [PS 02 requires]

## Decided by Dhruv and the team

Each card says what was chosen, why, and what else was on the table. If you disagree, reply with the
card's ID and what you would do instead.

[D2] 

### Enterprise layer on top of the counter agent

Decided by Dhruv: No enterprise layer for now.

Why
:   An enterprise layer would give distributors, FMCG brands or lenders a view across many shops through Gemini Enterprise. Dhruv chose to keep the build to the counter agent; the enterprise story then rests on the number of kiranas it can serve.

Other options
:   Distributors and FMCG brands as the paying customer · shop-owner insights only · lenders using consented ledger history.

Push back if
:   you think judges need a named enterprise customer to score “Indian enterprise” impact. D1 (no extra agent) was decided with it.

[D3] 

### Ledger API and database

Decided by Dhruv: FastAPI on Cloud Run, PostgreSQL on Cloud SQL.

Why
:   Everything stays on Google Cloud, so it runs on the $100 credits and reads well to Google judges. PostgreSQL enforces the ledger rules from the 22 Nov plan (balance checks, reversal entries instead of deletes).

Other options
:   FastAPI with Supabase or Neon, as the 22 Nov Gemini report suggested (quicker to set up, outside Google Cloud) · Firestore (no schema, harder to enforce ledger rules).

Push back if
:   Cloud SQL setup time is a risk for the 6 Dec deadline, or someone on the team is much faster with Supabase.

[D4] 

### Counter app framework

Decided by Dhruv: Flutter, Android first.

Why
:   Dhruv works in Flutter, and LiveKit has a Flutter SDK for the audio connection.

Other options
:   React Native (Expo) · a mobile web app (quicker to change, weaker microphone control).

Push back if
:   whoever builds the app is stronger in JavaScript or TypeScript, or iOS must be in the demo.

[D5] 

### Product name

Decided by Dhruv: Vocal Vyapar. The team name stays Net-Workers.

Why
:   Vocal Vyapar is already on the teammate's slides 1–4, so it needs the least rework.

Other options
:   Bol Invoice · Sahayak AI · Bot invoice (from the 22 Nov notes).

Push back if
:   another name fits the pitch better. Separately, slide 1's team-name field lists three names and should read only “Net-Workers”.

[D6] 

### Who approves when a rule is broken

Decided by Dhruv: The owner approves the helper's entry from their phone.

Why
:   PS 02 asks for a person to step in where approval or judgement is needed. A helper speaks at the counter; an entry with credit over the customer's limit, an unusual rate or an unknown customer sends an approval request to the owner's phone. This gives the demo a real second person.

Other options
:   The owner confirms their own rule breaks by voice · both.

Push back if
:   most target shops have no helper, so the owner is always alone at the counter. The request reaches the owner as a push notification in the app (D6b).

[D7] 

### Read-back before saving

Decided by Dhruv: Read back the total only, then save on “haan”.

Why
:   PS 02 lists a spoken read-back under transaction safety. Reading only the total (“Sharma ji, ₹20 udhaar, theek hai?”) keeps busy counters moving. The 22 Nov plan had no read-back before saving.

Other options
:   Read back every item, quantity and total · read back only udhaar sales · no read-back.

Push back if
:   you think a wrong item or quantity could slip through when only the total is read back.

[D8] 

### Languages in the demo

Decided by Dhruv: Hindi, Hinglish, Telugu, Tamil/Tanglish and English.

Why
:   PS 02 wants more than one language or code-switched speech. Telugu is on the teammate's slides; Tamil/Tanglish is the other example PS 02 names.

Other options
:   Hindi and Hinglish only (the 22 Nov plan) · add one more language.

Push back if
:   five languages cannot all be tested with real counter recordings before 6 Dec; two done well may score better.

[D9] 

### How the bill reaches the customer

Decided by Dhruv: Shown on the counter app only; WhatsApp comes later.

Why
:   Keeps the demo free of WhatsApp Business setup. WhatsApp was one of the pillars in the 22 Nov notes, so this is a change from that plan.

Other options
:   WhatsApp Cloud API test number (free, real messages to a few registered phones) · a verified production number.

Push back if
:   you see WhatsApp delivery as central to the pitch. The test number is a small step up.

[D10] 

### Bill format

Decided by Dhruv: A simple kachcha slip: items, quantities, rates, paid or udhaar, and the customer's total dues. No UPI QR (dropped 25 Nov).

Why
:   It matches small kirana sales.

Other options
:   A GST tax invoice with GSTIN, HSN codes and CGST/SGST · a slip now, with database fields ready for GST.

Push back if
:   target shops are GST-registered and customers expect tax invoices.

[D11] 

### Weak internet at the shop

Decided by Dhruv: Always online for the demo; offline support goes on the roadmap.

Why
:   A live voice conversation needs a connection anyway.

Other options
:   Record voice offline and process it later (loses the live back-and-forth).

Push back if
:   the demo story stresses Tier 3 connectivity and judges are likely to ask about it.

[D12] 

### Low stock, unknown items and duplicates

Decided by Dhruv: Low stock: warn by voice, then allow. Likely duplicate: ask before saving.

Why
:   Shows PS 02 exception handling without stopping the counter: “Stock mein sirf 1 hai, phir bhi likhun?” and “Yeh entry abhi likhi thi, dobara likhun?”. The 22 Nov plan allowed negative stock silently and had no duplicate check.

Other options
:   Allow silently · block the sale · no duplicate check (rely on undo).

Push back if
:   you have a firm rule for what counts as a “likely duplicate” (same customer and items within how many minutes?). That rule is not defined yet.

[D20] 

### Route from the phone to Gemini

Decided by Dhruv: Through LiveKit and our agent worker; the app never calls Gemini directly.

Why
:   Keeps the Gemini credentials, business rules, tool calls and the action log on a server we control, and keeps the app a thin client that can change without a new release. The LiveKit SDK cleans audio on the phone and LiveKit's WebRTC transport copes with weak networks.

Other options
:   Phone straight to Gemini with short-lived tokens (fewest hops; Google says it can be a little faster) · phone to our own WebSocket server, then Gemini (no LiveKit).

Push back if
:   a day-1 test on a real phone over mobile data shows the extra hops add a noticeable delay.

[D15] 

### How the worker reaches Gemini

Decided by team: Gemini Enterprise Agent Platform (formerly Vertex AI), not the Gemini Developer API.

Why
:   Both serve the same gemini-3.8-live model, so the answers don't change. Agent Platform signs the worker in with a Google Cloud service account instead of an API key, keeps Gemini in the same project, bill and audit logs as Cloud Run and Cloud SQL, doesn't use our data to train models, and lets us pick the region. Gemini 3.8 Live is generally available in asia-south1 (Mumbai); using that region is Claude's proposal and still needs the team's yes.

Other options
:   Gemini Developer API with an AI Studio key (simplest; Google picks the region; on the free tier Google may use the data and humans may review it) · LiveKit Inference (LiveKit bills for Gemini, no Google account).

Push back if
:   the day-1 test shows non-blocking tools (D16) don't work on Agent Platform, or replies are slower than on the Developer API. Switching is one setting in the LiveKit plugin. Still to check: Agent Platform's price for Live, and whether the $100 credits cover it.

[D1] 

### An extra ADK agent in the Gemini Enterprise app

Decided by Dhruv: No. No ADK agent and no Gemini Enterprise app agent.

Why
:   That agent would only be a second, text-only chatbot calling the same Ledger API tools; it has no part in the voice path. With no enterprise layer (D2), nobody would use it, and it adds build and deploy work before 6 Dec. Gemini Live already runs on Gemini Enterprise Agent Platform (D15).

Other options
:   Package the same tools with Google ADK on Agent Runtime and list it in the Gemini Enterprise app, for the shop owner or a back office to type questions.

Push back if
:   the 26 Nov hands-on session says judges expect an agent inside the Gemini Enterprise app for the 25% “Gemini Enterprise capability” score. It could come back as a small add-on, because it reuses the same tools.

[D3b] 

### Where LiveKit and the agent worker run

Decided by Dhruv: LiveKit Cloud hosts the room; our agent worker runs on Google Cloud.

Why
:   LiveKit Cloud handles the hard WebRTC part: servers, networks and scaling. The worker on Google Cloud signs in to Agent Platform with its attached service account, so no Gemini key file exists anywhere (D15), and the rules and tool calls stay next to the Ledger API and Cloud SQL.

Other options
:   Everything on LiveKit Cloud (lk agent create; least setup, but a Google key file has to be stored as a LiveKit secret) · LiveKit server and worker both self-hosted on Google Cloud (most control, most setup).

Push back if
:   setting up the always-on worker on Google Cloud takes too long; moving the worker to LiveKit Cloud is the fallback. It runs on a Compute Engine VM (D3c).

[D3c] 

### Which Google Cloud service runs the agent worker

Decided by Dhruv: A Compute Engine VM, always on.

Why
:   The worker has to stay connected to LiveKit all the time to take calls, and a VM is the simplest always-on option. It signs in to Agent Platform with its attached service account and needs no inbound ports, because the worker connects out to LiveKit over a WebSocket. LiveKit suggests starting at 4 cores and 8 GB per worker, for 10–25 calls at once.

Other options
:   Cloud Run worker pool (managed containers; LiveKit's docs don't mention it) · a normal Cloud Run service (scales to zero, so it doesn't fit).

Push back if
:   the VM's running cost eats too much of the credits. Machine size and monthly price are not checked yet; a smaller machine may be enough for the demo.

[D6b] 

### How the approval request reaches the owner

Decided by Dhruv: A push notification in the Vocal Vyapar app (Firebase Cloud Messaging), with Approve and Reject.

Why
:   The owner has the same app on their own phone, set as the owner, and approves with one tap. No extra provider is needed, it stays inside our app, and it fits the “one app, two roles” story. Until the owner answers, the sale is held as pending and nothing reaches the ledger.

Other options
:   Automated phone call (needs a telephony provider such as Twilio or Exotel, cost per call) · SMS or WhatsApp message (needs a gateway or the WhatsApp Cloud API, which D9 moved to later).

Push back if
:   owners in target shops often don't have a smartphone with our app, or notifications are missed. The app knows which phone is the owner's from the role picked on the device (D21).

[D21] 

### Sign-in for the owner and the helper

Decided by Dhruv: No sign-in for the demo. Each phone picks its role on first launch (owner or helper) for one demo shop.

Why
:   PS 02 doesn't ask for user sign-in: its “authorization” means a person approving a risky action, which D6 and D6b cover, and it accepts a mocked system. The owner's phone registers for the approval push as the owner, so the D6 flow works end to end. Accounts and sign-up are kept aside; the build stays a demo of the system and its design.

Other options
:   Phone number and OTP (Firebase Authentication) · Google sign-in · a shop PIN on the device.

Push back if
:   a judge asks how real shops stay secure: the answer is phone-number OTP sign-in (Firebase Authentication) in production. In the demo, anyone holding the owner's phone could approve.

[D14] 

### Which Gemini Live model

Decided by Dhruv: Gemini 3.8 Live.

Why
:   Generally available on Agent Platform, including asia-south1 (Mumbai), and the current Live model.

Other options
:   Gemini 3.1 Flash Live Preview (tool calls always wait; meant for the lowest latency; not checked on Agent Platform) · 3.8 Live Extended Thinking (Developer API only, so ruled out by D15).

Push back if
:   day-1 latency is too slow; then try 3.1 Flash Live, after checking Agent Platform offers it.

[D16] 

### Should Gemini wait for each tool's answer

Decided by Dhruv: Blocking for every ledger tool: Gemini stays silent until our Ledger API answers.

Why
:   Every number comes from a tool, so Gemini must never say a total before calculate\_total returns. Gemini 3.8 Live defaults to non-blocking, so this is set explicitly.

Other options
:   Non-blocking (Gemini keeps talking while the tool runs).

Push back if
:   the day-1 test fails: LiveKit's plugin code warns that tool-response scheduling isn't supported on Vertex (Agent Platform).

[D17] 

### Where the half-finished sale lives

Decided by Dhruv: In the agent worker's memory, filled through an update\_draft tool. No Redis for the demo.

Why
:   The draft survives interruptions and reconnections (D19), and the app can show it filling up live, which helps workflow visibility. Follows the TransactionDraft in the 22 Nov plan.

Other options
:   Inside Gemini's conversation, with Gemini passing every detail on each tool call · Redis.

Push back if
:   the worker restarts mid-sale often enough that drafts are lost; then move the draft to Redis or Cloud SQL.

[D18] 

### Who decides the shopkeeper has finished speaking

Decided by Dhruv: Gemini's built-in voice activity detection, always.

Why
:   One less part to build. The pause length is tuned on day 1 with real counter noise.

Other options
:   LiveKit's turn detector, with Gemini's detection switched off.

Push back if
:   tuning can't stop Gemini cutting the shopkeeper off mid-sentence in a noisy shop.

[D19] 

### How long one Gemini session lasts

Decided by Dhruv: One Gemini session per app user: opened when the helper or owner starts talking to the agent, kept open across customers.

Why
:   Opening a new session for every customer is too much at a busy counter. Google limits audio-only sessions to 15 minutes without context compression and each connection to about 10 minutes, so the worker turns on context compression and reconnects with session resumption when Gemini warns (GoAway). The draft lives in the worker (D17) and is cleared after every save or discard, so one customer's details never carry into the next sale.

Other options
:   A fresh session per customer (the earlier choice).

Push back if
:   the day-1 test shows a long session mixing up customers, or a noticeable gap when it reconnects.

[D22] 

### Agent framework inside the worker

Decided by Dhruv: LiveKit Agents, not Google ADK.

Why
:   Each tool has two halves: a thin wrapper in the worker that forwards Gemini's call, and the real deterministic logic (exact maths, rules, saving) in the Ledger API on Cloud Run, which the one-tap sale, owner approval and bill screen also use. The framework only decides how the wrappers are written, and both make tools from a Python function in one line. Gemini only decides to call a tool; the worker runs it. LiveKit Agents' Gemini plugin is verified for Gemini 3.8 Live on Agent Platform, while ADK live voice and ADK's LiveKit runner are both labelled Experimental. ADK would run inside the LiveKit worker anyway, so LiveKit stays either way. Our case is one voice agent with maths tools in a noisy shop; ADK's strength is several agents handing a call between them.

Other options
:   Google ADK inside the LiveKit worker, through ADK's LiveKit runner (same tools, Google framework) · an ADK agent hosted on Agent Runtime instead of our VM (audio streaming is Preview, experimental mode, 10-minute sessions, 10 live connections per minute; would reopen D3b, D3c and D20).

Push back if
:   the 26 Nov session says using Google ADK scores more on the 25% “Gemini Enterprise capability”. Switching is cheap: only the thin wrappers in the worker change, and the Ledger API stays the same.

[D13a] 

### Who pays

Decided by Dhruv: Freemium for shopkeepers: free daily entries, a paid monthly plan for heavy use.

Why
:   With no enterprise layer, the shopkeeper is the paying customer.

Other options
:   A flat monthly subscription from day one · decide with the team.

Push back if
:   the free limit and price, once the cost per voice entry is measured (D13b keeps voice to the entries that need it).

[D13b] 

### Which sales go through voice

Decided by Dhruv: Shopkeeper's choice per sale: voice by default for udhaar, payments and restock; voice or a one-tap button for small cash sales.

Why
:   Voice goes where the pain is, the khata, while busy hours can use a tap for a ₹10 cash sale. Cost per shop stays under control, and stock stays accurate as long as cash sales are tapped. Claude's rough estimate (unchecked prices): about ₹0.3–0.5 per voice entry. The demo shows voice for every entry; the tap button only has to exist.

Other options
:   Every sale by voice (most accurate stock, highest cost) · only udhaar, payments and restock by voice, cash sales not recorded (cheapest, but stock and low-stock warnings drift).

Push back if
:   measured cost per voice entry is much lower than the estimate, which would make every-sale voice affordable.

[D23] 

### Messages from the agent worker to the app

Decided by Dhruv, 1 Dec: Contract 1, fixed: LiveKit data messages on topic `agent-events`, 11 event types, the draft always sent whole.

Why
:   The app and the worker are built by different people (Dhruv and Niranjan). Fixing every message, its fields and what the app does with it means no screen state exists without an event behind it, and a reconnect can never leave the screen out of sync. Full text in the repo: contracts/agent-events.md.

Other options
:   LiveKit RPC calls · LiveKit text streams · let each side agree field by field while building.

Push back if
:   a screen needs something no event carries. Changes are additive only, approved by both owners (AGENTS.md rule 7).

## Messages from the agent worker to the app (contract 1, fixed)

Decided by Dhruv on 1 Dec (D23). Sent as LiveKit data messages, reliable, on topic `agent-events`, one JSON event per message: `{v, type, seq, ts, session_id, turn_id, data}`. `seq` goes up by 1 per session and the app ignores anything not newer. Money is always a decimal string such as "90.00". After any reconnect the worker re-sends the session state, the whole draft and any pending approval. The app shows only what these events say. Full contract, schema and a sample sale: `contracts/` in the [team repo](https://github.com/Dhruvk2004/Vocal-Vyapar).

| Type | When the worker sends it | Main fields | What the app does |
| --- | --- | --- | --- |
| session | Worker ready, reconnecting or ended | state, role, language | Mic button live / “Reconnecting…” / back to start |
| transcript | Gemini transcribes the user or the agent | speaker, text, final | Line in the conversation; a non-final line is replaced |
| turn | User or agent starts or stops speaking | phase, latency\_ms on agent\_started | Mic orb state; reply time for the turn |
| tool | A tool call starts and ends | call\_id, name, status, args, result\_summary, ms | One row in the action log |
| draft | After every update\_draft, after save/discard (null), on reconnect | full snapshot: customer, items, total, payment, missing, status | Replaces the bill card completely |
| readback | Agent is about to read the total back | draft\_id, text, total, payment | Bill card in the “Confirm?” state |
| saved | Ledger API confirmed the commit | draft\_id, txn\_id, total, payment, warnings | Green tick and toast |
| approval | Helper’s entry needs the owner; owner answers | approval\_id, status, reason | “Waiting for owner”, then the result |
| interrupted | Shopkeeper barged in | none | Stops the speaking state; last agent line cut off |
| undone | undo\_last succeeded | txn\_id, total | “Undone” toast |
| error | Anything the user should know | code, message, recoverable | Inline warning or error screen |

## For the whole team

Open questions for the whole team. Reply with the ID and your choice.

| ID | Question and options | Why it matters |
| --- | --- | --- |
| – | **Nothing open right now.**Every question raised so far is decided; the cards above say when to push back. |  |

## Technologies

Every technology in the plan, with its status. “Confirmed” means decided by Dhruv or the team, or written in
Dhruv's 22 Nov plan. “Team decides” waits on the decision ID shown. “Not needed now” was in an earlier draft and was
dropped by a later decision. “Proposal” came from Claude and has not been decided.

| Technology and what it is for | Status | Why |
| --- | --- | --- |
| AI and voice | | |
| --- | --- | --- |
| **Gemini Live API**hears the shopkeeper, decides the next step, speaks back | [Confirmed] | Decided by Dhruv, 24 Nov |
| **Gemini function calling (tool use)**how Gemini asks our Ledger API for lookups, totals and saving | [Confirmed] | Dhruv's plan, 22 Nov notes: maths by tools |
| **Gemini audio transcription (input and output)**the words as text for the screen and the action log | [Confirmed] | Live transcript in the 22 Nov plan; visibility in PS 02 |
| **Gemini 3.8 Live**the Live model the worker uses | [Confirmed] | D14 |
| **Gemini Enterprise Agent Platform (formerly Vertex AI)**hosts Gemini Live for us; the worker signs in with a service account | [Confirmed] | D15, decided by team |
| **Region asia-south1 (Mumbai)**where Gemini Live runs on Agent Platform | [Proposal] | D15: Gemini 3.8 Live is available there |
| **Gemini Enterprise app**making a text agent available inside the Gemini Enterprise app | [Not needed now] | D1: no extra agent |
| **Google ADK + Agent Runtime (formerly Vertex AI Agent Engine)**packaging our tools as an agent for Gemini Enterprise, or running the worker's agent | [Not needed now] | D1: no extra agent; D22: LiveKit Agents in the worker |
| Real-time voice | | |
| **LiveKit Flutter SDK (WebRTC)**mic, echo and noise removal on the phone, playback | [Confirmed] | D20 |
| **LiveKit Cloud (the room)**hosts the LiveKit server that relays audio between the phone and the worker | [Confirmed] | D20, D3b |
| **LiveKit Agents (Python) on Google Cloud**the worker: bridges the room to Gemini and runs tool calls through thin wrappers | [Confirmed] | D20, D22; Google plugin 1.8.5+ on Agent Platform (D15) |
| **Gemini's built-in voice activity detection**decides when the shopkeeper has finished speaking | [Confirmed] | D18 |
| Backend and data on Google Cloud | | |
| **Python 3.12 + FastAPI**the Ledger API: lookups, maths tools, rules, saving | [Confirmed] | D3 |
| **Pydantic**checks every tool call's data before it reaches the database | [Confirmed] | Dhruv's plan, 22 Nov notes |
| **Cloud Run**hosts the Ledger API | [Confirmed] | D3 |
| **Compute Engine VM**keeps the agent worker running all the time | [Confirmed] | D3c |
| **Cloud SQL for PostgreSQL**master transactions, stock and udhaar ledgers | [Confirmed] | D3 |
| **Draft in the worker's memory**holds the half-finished sale between turns (no Redis for the demo) | [Confirmed] | D17 |
| **Cloud Storage**storing bill PDFs | [Not needed now] | D9: bill shown in the app, no PDF sent |
| **BigQuery**copy of data for enterprise insights | [Not needed now] | D2: no enterprise layer; returns only if D2 changes |
| Counter app | | |
| **Flutter, Android first**the shopkeeper's counter app | [Confirmed] | D4 |
| **One-tap quick sale button**records a small cash sale without voice, by shopkeeper's choice | [Confirmed] | D13b |
| **UPI intent link + QR (upi://pay format)**customer scans to pay from the bill screen | [Not needed now] | Dropped by Dhruv, 25 Nov: bill shows this sale plus total dues |
| **Role picked on the device**owner or helper chosen on first launch, one demo shop | [Confirmed] | D21 |
| **Firebase Authentication**phone-number OTP sign-in for real shops | [Not needed now] | D21: no sign-in in the demo; production plan |
| **Firebase Cloud Messaging**push notification that asks the owner to approve | [Confirmed] | D6b |
| Security and build | | |
| **Short-lived LiveKit room tokens from our backend**the phone never holds a secret key | [Confirmed] | Dhruv's plan, 22 Nov notes |
| **Google Cloud service account**the worker's identity on Agent Platform, so there's no Gemini API key | [Confirmed] | D15 |
| **Secret Manager**stores the LiveKit API key and secret for the worker and backend | [Proposal] | fits the keys-on-server rule |
| **Cloud Logging**server logs and latency records | [Proposal] | Cloud Run sends logs there by default |
| **BMAD + AI-DLC**how the team plans and builds in short Bolts | [Confirmed] | Dhruv's plan, 22 Nov notes |
| **Test-driven maths and rule tools**tests written before the tools that touch money | [Confirmed] | Dhruv's plan, 22 Nov notes |
| **Claude Code / Cursor**the coding agents used to build | [Confirmed] | Dhruv's plan, 22 Nov notes |
| Not in the demo | | |
| **WhatsApp Cloud API**sending bills on WhatsApp | [Not needed now] | D9: later |
| **ReportLab PDF bills**making bill PDFs | [Not needed now] | D9, D10: kachcha slip shown in the app |

### For the “Technologies to be used” slide

Confirmed items only, in the slide's four groups. Add the bracketed lines once the team decides them.

#### 1 · AI and voice

- Gemini Live API (native audio-to-audio)
- Gemini function calling (tool use)
- Gemini audio transcription
- LiveKit Cloud (room) + LiveKit Agents worker on a Compute Engine VM

#### 2 · Backend and data on Google Cloud

- Python 3.12 + FastAPI + Pydantic on Cloud Run
- Cloud SQL (PostgreSQL)
- Gemini Enterprise Agent Platform (hosts Gemini Live)

#### 3 · Mobile app

- Flutter (Android first)
- LiveKit Flutter SDK (WebRTC, on-phone echo and noise removal)
- Bill screen (this sale plus total dues)
- Firebase Cloud Messaging (owner approval push)
- Owner or helper role picked on the device (demo)

#### 4 · Security and build

- Short-lived LiveKit tokens; keys only on the server
- Google Cloud service account for Gemini (no API key)
- BMAD + AI-DLC, test-driven maths tools

Remove from the current slide: Cloud Storage, BigQuery, WhatsApp Cloud API, ReportLab PDF bills, and any ADK or Gemini Enterprise app agent.
Secret Manager and Cloud Logging can stay as optional.

## Still to design

- Re-asking when speech is unclear because of noise (low-confidence input): required by PS 02, not designed yet
- The action log and latency screen in the app: the messages behind it are fixed (D23); the screen list is still open
- Measured numbers for the demo: time per entry, errors avoided, cost per transaction
- Unit economics: measured cost per voice entry against the freemium plan (D13a, D13b)
- Running cost for the demo: LiveKit Cloud plan and the Compute Engine machine size and price are not checked yet

Sources: Dhruv's Gemini architecture report (notes of 22 Nov), the teammate's slides 1–4, Dhruv's and the team's decisions (as of 1 Dec 2026),
the PS 02 problem statement, and the [contest page](https://hack2skill.com/event/buildwithgemini/).
Logos from Simple Icons.
