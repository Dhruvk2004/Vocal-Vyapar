"""Contract 3 routes the app calls (settled 2 Dec, R1–R6) and `POST /devices` (contract 4).

`GET /me`, `PUT /me`, `POST /shops` and `POST /shops/join` take the signed-in user, who may not have a shop
yet. Shop and role always come from the membership row (D24).
"""
import re
from datetime import timedelta

from fastapi import APIRouter, HTTPException
from sqlalchemy import func, select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app import livekit, shops
from app.deps import AppMember, AppUser, SessionDep
from app.models import Device, JoinAttempt, Membership, Shop, User
from app.routers._stub import errors
from app.schemas.account import CreateShopIn, CreateShopOut, DeviceIn, JoinIn, JoinOut, Me, NameIn, TokenIn, TokenOut
from app.schemas.common import Ok

router = APIRouter(tags=["account"])

NOT_MEMBER = HTTPException(status_code=404, detail="not_member")
WRONG_CODE = HTTPException(status_code=404, detail="wrong_code")
ALREADY_MEMBER = HTTPException(status_code=409, detail="already_member")
TOO_MANY_TRIES = HTTPException(status_code=429, detail="too_many_tries")
NOT_CONFIGURED = HTTPException(status_code=503, detail="not_configured")

WRONG_TRIES_ALLOWED = 5
WRONG_TRIES_WINDOW = timedelta(minutes=15)


def normalize_code(typed: str) -> str:
    """The same as the app's ShopCode.normalize: no spaces, capital letters."""
    return re.sub(r"\s", "", typed).upper()


def _me(session: Session, user: User) -> Me:
    row = session.execute(
        select(Membership, Shop).join(Shop, Shop.id == Membership.shop_id).where(Membership.user_id == user.id)
    ).first()
    if row is None:
        raise NOT_MEMBER
    membership, shop = row
    return Me(
        user_id=user.id,
        name=user.name,
        role=membership.role,
        shop_id=shop.id,
        shop_name=shop.name,
        shop_code=shop.code if membership.role == "owner" else None,
    )


@router.get("/me", response_model=Me, responses=errors(_401="unauthenticated", _404="not_member"))
def me(session: SessionDep, user: AppUser):
    """Who this account is, in which shop. Creates the user row on the first call."""
    return _me(session, user)


@router.put("/me", response_model=Me, responses=errors(_401="unauthenticated", _404="not_member"))
def set_my_name(body: NameIn, session: SessionDep, user: AppUser):
    """Saves the person's name, asked once by the app when GET /me has none. It is what Today shows as
    "entered by", the helper's name on an approval, and the name in the owner's push."""
    answer = _me(session, user)  # 404 before anything is saved
    user.name = body.name
    session.commit()
    return answer.model_copy(update={"name": body.name})


@router.post(
    "/shops",
    status_code=201,
    response_model=CreateShopOut,
    responses=errors(_401="unauthenticated", _409="already_member"),
)
def create_shop(body: CreateShopIn, session: SessionDep, user: AppUser):
    """Creates a shop with this account as its owner, and answers its join code; GET /me then shows the
    owner and the code. The shop starts as a copy of the demo shop's customers, products, stock and opening
    dues, under its own ids, so the demo and other shops are never touched (app/shops.py).

    One account works in one shop (D24): an owner, or a helper of any shop, gets 409. All or nothing: a
    failure leaves no shop behind.
    """
    try:
        shop = shops.create(session, user_id=user.id, name=body.name)
        session.commit()
    except shops.AlreadyMember:
        raise ALREADY_MEMBER from None
    except IntegrityError:  # the same account creating, or creating and joining, at once
        session.rollback()
        raise ALREADY_MEMBER from None
    except Exception:
        session.rollback()
        raise
    return CreateShopOut(shop_id=shop.id, shop_name=shop.name, code=shop.code)


@router.post(
    "/shops/join",
    response_model=JoinOut,
    responses=errors(_401="unauthenticated", _404="wrong_code", _409="already_member", _429="too_many_tries"),
)
def join_shop(body: JoinIn, session: SessionDep, user: AppUser):
    """Makes this account a helper in the shop with this code. 5 wrong codes in 15 minutes → 429.

    One account works in one shop (D24): an owner, or a helper of any shop, gets 409 whatever the code.
    While the limit is reached even the right code is refused, so guessing gains nothing.
    """
    if session.get(Membership, user.id) is not None:
        raise ALREADY_MEMBER
    wrong_lately = session.scalar(
        select(func.count())
        .select_from(JoinAttempt)
        .where(
            JoinAttempt.user_id == user.id,
            JoinAttempt.ok.is_(False),
            JoinAttempt.at > func.now() - WRONG_TRIES_WINDOW,
        )
    )
    if wrong_lately >= WRONG_TRIES_ALLOWED:
        raise TOO_MANY_TRIES
    shop = session.scalar(select(Shop).where(Shop.code == normalize_code(body.code)))
    session.add(JoinAttempt(user_id=user.id, ok=shop is not None))
    if shop is None:
        session.commit()
        raise WRONG_CODE
    session.add(Membership(user_id=user.id, shop_id=shop.id, role="helper"))
    try:
        session.commit()
    except IntegrityError:  # the same account joining twice at once
        session.rollback()
        raise ALREADY_MEMBER from None
    return JoinOut(shop_id=shop.id, shop_name=shop.name)


@router.post(
    "/livekit/token",
    response_model=TokenOut,
    responses=errors(
        _401="unauthenticated", _403="not_member", _429="too_many_tries", _503="not_configured (LiveKit keys missing)"
    ),
)
def livekit_token(body: TokenIn, member: AppMember):
    """A new room for this sitting, with the agent dispatched into it (contract 3 steps 1–5).

    10 a minute per person (step 1): the app asks once per mic tap after a sitting ends, so more means a loop.
    """
    if not livekit.token_requests.allow(member.user_id):
        raise TOO_MANY_TRIES
    try:
        granted = livekit.room_token(
            user_id=member.user_id, shop_id=member.shop_id, role=member.role, language=body.language
        )
    except livekit.NotConfigured:
        raise NOT_CONFIGURED from None
    return TokenOut(url=granted.url, token=granted.token, room=granted.room)


@router.post("/devices", response_model=Ok, responses=errors(_401="unauthenticated", _403="not_member"))
def register_device(body: DeviceIn, member: AppMember, session: SessionDep):
    """Saves this phone's FCM token. Several per account (R12); pushes go to all of them. Sending the same
    token again only refreshes it; a token now signed in to another account moves to that account."""
    session.execute(
        insert(Device)
        .values(user_id=member.user_id, fcm_token=body.fcm_token)
        .on_conflict_do_update(
            index_elements=[Device.fcm_token], set_={"user_id": member.user_id, "updated_at": func.now()}
        )
    )
    session.commit()
    return Ok()
