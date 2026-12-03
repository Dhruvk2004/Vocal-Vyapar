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

## Test
```bash
make backend-test
```
