# backend/: Ledger API (owner: Khushbu)

FastAPI on Cloud Run + Cloud SQL (PostgreSQL). Holds every deterministic tool: lookups, exact totals, rule
checks, save/undo, approvals, the FCM push to the owner. The model never calculates; this service does.

## Run locally
```bash
make setup                      # from the repo root, once
cd backend && ../.venv/bin/uvicorn app.main:app --reload --port 8080
```
Open http://localhost:8080/docs. The generated spec at `/openapi.json` **is contract 2**.

## Contract 2 in short
The models are in `app/schemas/` (`tools.py` for the worker, `account.py` and `reads.py` for the app).
Every route answers 501 `{"detail": "not_built"}` until its PR lands; the fields don't change when it does.

- **Money** is a decimal string with 2 places (`"90.00"`), never a number. **Quantities** are whole numbers ≥ 1.
- **Errors** are `{"detail": "<code>"}`; each route lists its codes in the spec. A malformed request is 422.
- **The app** sends `Authorization: Bearer <Firebase ID token>`. **The worker** sends a Google ID token of its
  VM's service account plus `X-VV-User: <user_id from the dispatch metadata>`. Shop and role always come from
  the membership, never from the request.
- **The tools keep no draft:** every call carries the customer, items and payment it needs. `draft_id` is only
  an idempotency key on the calls that save (`commit`, `record_payment`, `restock`).
- **Approvals:** `commit` answers `saved` or `pending` (by `status`). After `pending` the worker only polls
  `GET /approvals/{id}`; once approved, its `saved` field holds what contract 1's `saved` event needs.
- **Today** means the India day (Asia/Kolkata).
- **Names** come from the person, never the seed: `GET /me` has `name` (null until given); the app asks once and
  sends `PUT /me {name}`. A Google sign-in fills it from the Google account.

## Sign-in
Every route checks who is calling (`app/deps.py`); shop and role always come from the membership row.
- **App routes:** the Firebase ID token, checked against `FIREBASE_PROJECT_ID` (default `vocalvyapar`). The user
  row is created on the first call. 401 `unauthenticated`, 403 `not_member`, 403 `owner_only`.
- **Tool routes:** the worker's Google ID token, accepted only from `WORKER_SA_EMAIL` with audience
  `WORKER_AUDIENCE` (this service's URL), plus `X-VV-User`. Both unset = every worker call is 401.
- **Local work on the worker:** `WORKER_AUTH_DEV=true` accepts `X-VV-User` without a token. Never on Cloud Run
  (the service refuses to start with it there).

## Database
PostgreSQL 16. Locally: `brew install postgresql@16`, `brew services start postgresql@16`, then
`createdb vocal_vyapar` (dev) and `createdb vocal_vyapar_test` (tests). From backend/:
```bash
../.venv/bin/python -m app.db init       # tables, append-only triggers, the dues and stock views
../.venv/bin/python -m app.seed load     # the demo shop from contracts/seed/ (once; again changes nothing)
../.venv/bin/python -m app.seed reset    # back to exactly the seed: before every scenario and every take
```
`DATABASE_URL` picks the database (default `postgresql+psycopg://localhost/vocal_vyapar`).

- **Append-only:** `txns`, `txn_lines`, `stock_moves` and `credit_moves` refuse UPDATE and DELETE (Postgres
  triggers). A mistake is undone by a reversal entry (D3). Dues and stock are sums of moves (views
  `customer_dues`, `product_stock`); the seed's opening dues and stock are one `opening` entry.
- **Held sales** wait on their `approvals` row and reach the ledger only when the owner approves.
- **Reset** keeps accounts, memberships and push devices, so a helper who joined stays joined.

## Test
```bash
make backend-test
```
The database tests use `TEST_DATABASE_URL` (default the local `vocal_vyapar_test`, which they empty). Without
Postgres they are skipped and say so; every other test still runs.
