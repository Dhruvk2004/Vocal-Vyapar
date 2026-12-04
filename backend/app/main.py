"""Ledger API entry point. Run locally: `uvicorn app.main:app --reload --port 8080` from backend/.

/openapi.json is contract 2: the tools the worker calls, the routes the app calls, every request
and answer field, and the error codes.
"""
from fastapi import FastAPI
from fastapi.responses import JSONResponse

from app import db
from app.deps import check_worker_dev_setting
from app.routers import account, reads, tools

check_worker_dev_setting()

app = FastAPI(
    title="Vocal Vyapar Ledger API",
    version="0.2.0",
    description=(
        "Contract 2 (owner: Khushbu). Money is always a decimal string with 2 places, never a number. "
        'Errors are `{"detail": "<code>"}`. Shop and role always come from the caller\'s membership.'
    ),
)
app.include_router(account.router)
app.include_router(tools.router)
app.include_router(reads.router)


@app.get("/health", tags=["ops"])
def health():
    """Up, and whether the database answers. 503 when it doesn't, so a bad deploy shows at once."""
    try:
        db.ping()
    except Exception:
        return JSONResponse(status_code=503, content={"status": "ok", "database": "unreachable"})
    return {"status": "ok", "database": "ok"}
