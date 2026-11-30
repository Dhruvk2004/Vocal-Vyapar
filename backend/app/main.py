"""Ledger API entry point. Run locally: `uvicorn app.main:app --reload --port 8080` from backend/."""
from fastapi import FastAPI

from app.routers import tools

app = FastAPI(title="Vocal Vyapar Ledger API", version="0.1.0")
app.include_router(tools.router)


@app.get("/health", tags=["ops"])
async def health() -> dict[str, str]:
    return {"status": "ok"}
