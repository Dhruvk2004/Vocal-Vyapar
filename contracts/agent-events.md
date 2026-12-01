# Contract 1: agent events (agent worker → app), v1, FIXED

**Producer:** agent worker (`agent/`, Niranjan). **Consumer:** counter app (`app/`, Dhruv).
**Status:** fixed on 1 Dec 2026 (decision D23, decided by Dhruv). Changes follow working rule 7 in `AGENTS.md`:
additive only, both owners approve, update `agent-events.schema.json` + the sample fixture + this file in one PR.

Machine-readable rules: [`agent-events.schema.json`](agent-events.schema.json).
Full example of one sale: [`fixtures/agent-events.sample.jsonl`](fixtures/agent-events.sample.jsonl).
Check any recorded file: `python3 contracts/check_events.py <file.jsonl>`.

## 1. How it is sent

- LiveKit **data messages**, `reliable = true`, **topic `agent-events`**.
- Payload: UTF-8 JSON, **one event per message**.
- Sent by the agent worker into the room the app joined. The app listens only to topic `agent-events`.
- Money is always a **decimal string with 2 places** (`"90.00"`), never a float. The app never calculates money.

## 2. The envelope (every event)

```json
{
  "v": 1,
  "type": "draft",
  "seq": 14,
  "ts": "2026-12-01T10:15:04.210Z",
  "session_id": "s-7f3a",
  "turn_id": "t-0003",
  "data": { }
}
```

| Field | Type | Rule |
|---|---|---|
| `v` | int | Contract version. Always `1` for now. |
| `type` | string | One of the 11 types below. |
| `seq` | int | Starts at 1 for each `session_id` and goes up by 1 for every event. The app **ignores any event whose `seq` is not higher** than the last one it applied for that session. |
| `ts` | string | UTC time the worker sent it, ISO 8601 with milliseconds. |
| `session_id` | string | One per Gemini session (one per app user, D19). A new id after a full restart; the **same id** after a GoAway resume. |
| `turn_id` | string or null | Groups everything from one "user speaks → agent answers" turn. `null` for `session` events. |
| `data` | object or null | Type-specific, below. |

## 3. The 11 event types

| # | `type` | When the worker sends it | `data` | What the app does |
|---|---|---|---|---|
| 1 | `session` | Worker joined and Gemini is ready; reconnecting (GoAway); session ended | `{state: "ready"\|"reconnecting"\|"ended", role: "owner"\|"helper", language: "hi"\|"ta"\|"te"\|"en"}` | `ready`: mic button live. `reconnecting`: "Reconnecting…" strip, mic disabled. `ended`: back to start screen. |
| 2 | `transcript` | Gemini sends input or output transcription | `{speaker: "user"\|"agent", text, final: bool}` | Shows the line in the conversation. A non-final line **replaces** the previous non-final line of the same speaker in the same turn. |
| 3 | `turn` | User starts / stops speaking; agent starts / stops speaking | `{phase: "user_started"\|"user_ended"\|"agent_started"\|"agent_ended", latency_ms?: int}` | Listening / thinking / speaking state of the mic orb. On `agent_started`, shows `latency_ms` as the reply time for this turn. |
| 4 | `tool` | A tool call starts and when it ends | `{call_id, name, status: "started"\|"finished"\|"failed"\|"cancelled", args?, result_summary?, ms?, error?}` | Adds or updates one row in the action log ("Looking up customer… 182 ms"). |
| 5 | `draft` | **After every `update_draft`**, after a save or discard (with `null`), and on every reconnect | **Full snapshot** (below) or `null` | **Replaces** the bill card completely. `null` clears it. Never merges. |
| 6 | `readback` | Agent is about to read the total back | `{draft_id, text, total, payment}` | Bill card goes to the "Confirm?" state with the total highlighted. |
| 7 | `saved` | Ledger API confirmed the commit | `{draft_id, txn_id, total, payment, customer_balance?, warnings: []}` | Green tick, "Saved" toast with the total; shows warnings such as low stock. |
| 8 | `approval` | A helper's entry needs the owner; when the owner answers | `{approval_id, draft_id, status: "pending"\|"approved"\|"rejected"\|"expired", reason}` | `pending`: bill card shows "Waiting for owner". Other states: result banner. |
| 9 | `interrupted` | Gemini reports the user barged in | `{}` | Stops the "speaking" state at once; marks the last agent line as cut off. |
| 10 | `undone` | `undo_last` succeeded | `{txn_id, total}` | "Undone" toast; removes the tick. |
| 11 | `error` | Anything the user should know about | `{code, message, recoverable: bool}` | `recoverable: true`: inline warning, keep going. `false`: error screen with Retry. |

### The `draft` snapshot

```json
{
  "draft_id": "d-0002",
  "intent": "sale",
  "customer": {"id": "c-meena", "name": "Meena didi", "due": "550.00", "credit_limit": "600.00"},
  "items": [
    {"product_id": "p-water-1l", "name": "Water bottle", "qty": 2, "unit_price": "20.00", "line_total": "40.00"},
    {"product_id": "p-parleg", "name": "Parle-G", "qty": 5, "unit_price": "10.00", "line_total": "50.00"}
  ],
  "total": "90.00",
  "payment": "credit",
  "missing": [],
  "status": "ready_for_readback"
}
```

| Field | Values |
|---|---|
| `intent` | `"sale"`, `"payment"`, `"restock"` or `null` (not known yet) |
| `customer` | `{id, name, due?, credit_limit?, is_new?}` or `null`. `due` and `credit_limit` are decimal strings copied from `lookup_customer` (what the customer owes **before** this sale, and their limit); the app shows them as they are and never works out "due after this sale" (that comes in `saved.customer_balance`). `is_new: true` when the customer was added in this sale with `add_customer` (R17). All three added 2 Dec 2026, additive (rule 7). |
| `items[]` | `qty` is an int; `unit_price` / `line_total` decimal strings or `null` until the Ledger API priced them |
| `total` | decimal string from `calculate_total`, or `null` |
| `payment` | `"cash"`, `"credit"` or `null` |
| `missing` | slots the agent still has to ask for, e.g. `["payment"]` |
| `status` | `"filling"`, `"ready_for_readback"`, `"awaiting_approval"`, `"saved"`, `"discarded"` |

## 4. Reconnects

Whenever the app (re)joins the room, or the worker resumes the Gemini session after a GoAway, the worker sends, in order:
1. `session` with the current state,
2. the current `draft` snapshot (or `null`),
3. the current `approval` if one is `pending`.

Because `draft` is always a full snapshot and `seq` filters old events, the screen can never drift from the worker's state.

## 5. Rules for both sides

- The app shows **only** what these events say. A screen state with no event behind it is not built.
- The worker sends **nothing else** on topic `agent-events`. New needs = new optional field or new type, through rule 7.
- Tool `args` and `result_summary` are for display only. The app never acts on them.
- Example values in this file and the fixture (names, prices, ids) are examples; the real ones come from the demo shop seed (contract 5).
