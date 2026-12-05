"""Ledger API entry point. Run locally: `uvicorn app.main:app --reload --port 8080` from backend/.

/openapi.json is contract 2: the tools the worker calls, the routes the app calls, every request
and answer field, and the error codes.
"""
import logging
import time

from fastapi import FastAPI, Request
from fastapi.exception_handlers import request_validation_exception_handler
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from app import db
from app.deps import check_worker_dev_setting
from app.routers import account, reads, tools
from app.settings import settings

check_worker_dev_setting()

app = FastAPI(
    title="Vocal Vyapar Ledger API",
    version="0.2.0",
    description=(
        "Contract 2 (owner: Khushbu). Money is always a decimal string with 2 places, never a number. "
        'Errors are `{"detail": "<code>"}`. Shop and role always come from the caller\'s membership.'
    ),
)
log = logging.getLogger("vv.requests")
if not log.handlers:
    _handler = logging.StreamHandler()
    _handler.setFormatter(logging.Formatter("%(message)s"))
    log.addHandler(_handler)
    log.setLevel(logging.INFO)
    log.propagate = False


@app.middleware("http")
async def time_each_request(request: Request, call_next):
    """`Server-Timing: app;dur=<ms>` on every answer and one log line per request (J4), so the worker's
    latency summary can tell tool time from Gemini time. Logs the path and status only: never headers,
    bodies or query strings (tokens, names)."""
    started = time.perf_counter()
    response = await call_next(request)
    ms = (time.perf_counter() - started) * 1000
    response.headers["Server-Timing"] = f"app;dur={ms:.1f}"
    log.info("%s %s %s %.1fms", request.method, request.url.path, response.status_code, ms)
    return response


@app.exception_handler(RequestValidationError)
async def log_refused_fields(request: Request, error: RequestValidationError):
    """One log line per 422 naming each refused field and why, e.g. `body.amount:string_pattern_mismatch`,
    so a tool call the model got wrong shows which field to fix. Never the values (names, amounts, tokens).
    The answer itself is FastAPI's usual 422."""
    fields = " ".join(f"{'.'.join(str(part) for part in e['loc'])}:{e['type']}" for e in error.errors())
    log.info("422 %s %s %s", request.method, request.url.path, fields)
    return await request_validation_exception_handler(request, error)


# Added last, so it runs first: a browser's preflight (OPTIONS, never signed in) is answered here before any
# route or sign-in check. Real calls still need their token; this only lets the web build read the answer.
# The app sends a Bearer header and no cookies, so no credentials.
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origin_list,
    allow_origin_regex=settings.cors_origin_regex or None,
    allow_methods=["GET", "POST", "PUT", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type"],
    allow_credentials=False,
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
