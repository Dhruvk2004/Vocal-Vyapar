"""Contract 3 routes the app calls (settled 2 Dec, R1–R6) and `POST /devices` (contract 4)."""
from fastapi import APIRouter

from app.deps import AppCaller
from app.routers._stub import errors, not_built
from app.schemas.account import DeviceIn, JoinIn, JoinOut, Me, NameIn, TokenIn, TokenOut
from app.schemas.common import Ok

router = APIRouter(tags=["account"])


@router.get("/me", response_model=Me, responses=errors(_401="unauthenticated", _404="not_member"))
async def me(caller: AppCaller):
    """Who this account is, in which shop. Creates the user row on the first call."""
    raise not_built()


@router.put("/me", response_model=Me, responses=errors(_401="unauthenticated", _404="not_member"))
async def set_my_name(body: NameIn, caller: AppCaller):
    """Saves the person's name, asked once by the app when GET /me has none. It is what Today shows as
    "entered by", the helper's name on an approval, and the name in the owner's push."""
    raise not_built()


@router.post(
    "/shops/join",
    response_model=JoinOut,
    responses=errors(_401="unauthenticated", _404="wrong_code", _409="already_member", _429="too_many_tries"),
)
async def join_shop(body: JoinIn, caller: AppCaller):
    """Makes this account a helper in the shop with this code. 5 wrong codes in 15 minutes → 429."""
    raise not_built()


@router.post(
    "/livekit/token",
    response_model=TokenOut,
    responses=errors(_401="unauthenticated", _403="not_member", _429="too_many_tries"),
)
async def livekit_token(body: TokenIn, caller: AppCaller):
    """A new room for this sitting, with the agent dispatched into it (contract 3 steps 1–5)."""
    raise not_built()


@router.post("/devices", response_model=Ok, responses=errors(_401="unauthenticated", _403="not_member"))
async def register_device(body: DeviceIn, caller: AppCaller):
    """Saves this phone's FCM token. Several per account (R12); pushes go to all of them."""
    raise not_built()
