# backend/: Ledger API (owner: Khushbu)

FastAPI on Cloud Run + Cloud SQL (PostgreSQL). Holds every deterministic tool: lookups, exact totals, rule
checks, save/undo, approvals, the FCM push to the owner. The model never calculates; this service does.

## Run locally
```bash
make setup                      # from the repo root, once
cd backend && ../.venv/bin/uvicorn app.main:app --reload --port 8080
```
Open http://localhost:8080/docs. The generated spec at `/openapi.json` **is contract 2** once Khushbu
fills in the models.

## Test
```bash
make backend-test
```
