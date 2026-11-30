"""Tool endpoints the agent worker calls (contract 2, owner: Khushbu).

The names come from the architecture (Deterministic tools box). Request and response models are NOT
agreed yet: Khushbu writes them in this file, FastAPI publishes them at /openapi.json, and that spec is
contract 2. Until then every endpoint answers 501 so nobody codes against a guess.
"""
from fastapi import APIRouter, HTTPException

router = APIRouter(prefix="/tools", tags=["tools"])

TOOL_NAMES = (
    "lookup_customer",
    "lookup_product",
    "calculate_total",
    "check_rules",
    "commit",
    "undo_last",
    "record_payment",
    "restock",
    "show_bill",
)


def _not_built(name: str):
    async def endpoint() -> None:
        raise HTTPException(status_code=501, detail=f"{name}: contract 2 not written yet")

    endpoint.__name__ = name
    return endpoint


for _name in TOOL_NAMES:
    router.add_api_route(f"/{_name}", _not_built(_name), methods=["POST"], name=_name)
