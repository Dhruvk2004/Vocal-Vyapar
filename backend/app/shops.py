"""A signed-in account creates its own shop and becomes its owner (POST /shops, P6). Owner: Khushbu.

So an evaluator can try the owner side with their own account: before this only the seed's owner uid could
own a shop (R21), and joining by code only ever makes a helper. The new shop starts as a copy of the demo's
customers, products, stock and opening dues (products can't be added by voice, and an empty shop can't sell
anything), under its own ids, so the demo and every other shop are never touched.

One account, one shop (D24): an account with any membership gets AlreadyMember. Everything is written in the
caller's one transaction; the router commits, so a failure leaves no half-made shop.
"""
import secrets
from decimal import Decimal

from sqlalchemy import select
from sqlalchemy.orm import Session

from app import seed
from app.models import Membership, Shop

# Capital letters and digits, as the app's ShopCode accepts ([A-Z0-9]{6}), less the ones misread aloud or on
# a small screen: 0/O, 1/I.
CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
CODE_TRIES = 20


class AlreadyMember(Exception):
    pass


def new_code() -> str:
    return "".join(secrets.choice(CODE_ALPHABET) for _ in range(6))


def _free_code(session: Session) -> str:
    for _ in range(CODE_TRIES):
        code = new_code()
        if session.scalar(select(Shop.id).where(Shop.code == code)) is None:
            return code
    raise RuntimeError("no free shop code")  # 32^6 codes: never, short of a broken generator


def create(session: Session, *, user_id: str, name: str) -> Shop:
    """Writes the shop, the owner's membership and the seed's contents; flushes, never commits."""
    if session.get(Membership, user_id) is not None:
        raise AlreadyMember
    template = seed.read_seed()
    suffix = secrets.token_hex(4)
    shop = Shop(
        id=f"shop-{suffix}",
        name=name,
        code=_free_code(session),
        default_credit_limit=Decimal(template["shop"]["default_credit_limit"]),
        timezone=template["shop"]["timezone"],
    )
    session.add(shop)
    session.flush()
    session.add(Membership(user_id=user_id, shop_id=shop.id, role="owner"))
    session.flush()  # an account creating twice at once fails here (memberships.user_id is the key)
    seed.write_contents(session, template, shop_id=shop.id, id_suffix=suffix)
    return shop
