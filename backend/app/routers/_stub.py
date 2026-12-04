"""Helpers shared by the contract 2 routers while their logic is still being built."""
from fastapi import HTTPException

from app.schemas.common import ErrorBody

NOT_BUILT = "not_built"


def not_built() -> HTTPException:
    """Every route answers this until its PR lands, so nobody codes against a guess."""
    return HTTPException(status_code=501, detail=NOT_BUILT)


def errors(*, unbuilt: bool = False, **codes_by_status: str) -> dict[int | str, dict]:
    """OpenAPI `responses` for a route: `errors(_404="wrong_code", _409="already_member")`.

    Every error body is `{"detail": "<code>"}`; several codes for one status are separated by " | ".
    `unbuilt=True` adds the 501 a route answers until its PR lands; built routes don't list it.
    """
    out: dict[int | str, dict] = {}
    for key, codes in codes_by_status.items():
        out[int(key.lstrip("_"))] = {"model": ErrorBody, "description": f"`detail`: {codes}"}
    if unbuilt:
        out[501] = {"model": ErrorBody, "description": f"`detail`: {NOT_BUILT} (until this route's PR lands)"}
    return out
