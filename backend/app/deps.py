"""Who is calling, checked on every route (contract 3, D24, Q1).

- **The app** sends `Authorization: Bearer <Firebase ID token>`. Its signature, expiry, audience and issuer
  are checked against project `FIREBASE_PROJECT_ID` (google-auth; no Google login needed). The user row is created on the first call, named from the Google
  account when there is one. Shop and role come only from the membership row.
- **The worker** sends a Google ID token of its VM's service account (audience `WORKER_AUDIENCE`, email
  `WORKER_SA_EMAIL`) plus `X-VV-User: <user_id>` from the dispatch metadata. The API then acts as that
  user, in that user's shop and role. `WORKER_AUTH_DEV=true` skips the token check for local work only
  and is refused on Cloud Run (gap 6).
- A missing worker setting fails closed: every worker call is 401.

Errors: 401 `unauthenticated`, 403 `not_member`, 403 `owner_only`.
"""
import os
import threading
import time
from collections.abc import Iterator
from dataclasses import dataclass
from typing import Annotated, Literal

from fastapi import Depends, Header, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.orm import Session

from app import db
from app.models import Membership, User
from app.settings import settings

firebase_bearer = HTTPBearer(
    scheme_name="FirebaseIdToken",
    description="The app: `Authorization: Bearer <Firebase ID token>` (R4).",
    auto_error=False,
)
worker_bearer = HTTPBearer(
    scheme_name="WorkerIdToken",
    description="The agent worker: `Authorization: Bearer <Google ID token of the VM's service account>`, "
    "audience = this service's URL (Q1).",
    auto_error=False,
)

VVUser = Annotated[
    str,
    Header(
        alias="X-VV-User",
        min_length=1,
        max_length=128,
        description="Firebase uid of the person in the room, from the dispatch metadata's user_id.",
    ),
]
VVUserOptional = Annotated[
    str | None,
    Header(
        alias="X-VV-User",
        min_length=1,
        max_length=128,
        description="Sent only by the worker, with its own token (Q1). The app leaves it out.",
    ),
]

UNAUTHENTICATED = HTTPException(status_code=401, detail="unauthenticated")
NOT_MEMBER = HTTPException(status_code=403, detail="not_member")
OWNER_ONLY = HTTPException(status_code=403, detail="owner_only")


class BadToken(Exception):
    """Any token that is missing, expired, for another project or audience, or badly signed."""


# ---- token checks (tests replace these two functions) ------------------------------------------


def verify_firebase_token(token: str) -> dict:
    """Signature, expiry, audience and issuer of a Firebase ID token. Needs no Google login."""
    from google.auth import exceptions
    from google.auth.transport import requests
    from google.oauth2 import id_token

    project = settings.firebase_project_id
    try:
        claims = id_token.verify_firebase_token(token, requests.Request(), audience=project)
    except (ValueError, exceptions.GoogleAuthError) as e:
        raise BadToken(str(e)) from e
    if claims.get("iss") != f"https://securetoken.google.com/{project}" or not claims.get("sub"):
        raise BadToken("not this project's Firebase token")
    return claims


def verify_worker_token(token: str) -> dict:
    from google.auth import exceptions
    from google.auth.transport import requests
    from google.oauth2 import id_token

    if not (settings.worker_audience and settings.worker_sa_email):
        raise BadToken("worker sign-in is not configured")
    try:
        claims = id_token.verify_oauth2_token(token, requests.Request(), audience=settings.worker_audience)
    except (ValueError, exceptions.GoogleAuthError) as e:
        raise BadToken(str(e)) from e
    if claims.get("email") != settings.worker_sa_email or not claims.get("email_verified"):
        raise BadToken("not the worker's service account")
    return claims


class _TokenCache:
    """A checked token stays good until it expires. The worker reuses one token for about an hour, so
    a tool call doesn't pay for a signature check each time (J4)."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._claims: dict[str, dict] = {}

    def get(self, token: str, verify) -> dict:
        now = time.time()
        with self._lock:
            hit = self._claims.get(token)
        if hit is not None and hit.get("exp", 0) > now + 5:
            return hit
        claims = verify(token)
        with self._lock:
            if len(self._claims) > 2000:
                self._claims = {t: c for t, c in self._claims.items() if c.get("exp", 0) > now}
            self._claims[token] = claims
        return claims

    def clear(self) -> None:
        with self._lock:
            self._claims.clear()


firebase_tokens = _TokenCache()
worker_tokens = _TokenCache()


def check_worker_dev_setting() -> None:
    """Called at start-up: the dev shortcut must never run on Cloud Run (K_SERVICE is set there)."""
    if settings.worker_auth_dev and os.environ.get("K_SERVICE"):
        raise RuntimeError("WORKER_AUTH_DEV must not be set on Cloud Run")


# ---- who the caller is ---------------------------------------------------------------------------


@dataclass(frozen=True)
class Member:
    user_id: str
    name: str | None
    shop_id: str
    role: Literal["owner", "helper"]
    via: Literal["app", "worker"]

    @property
    def display_name(self) -> str:
        """Never empty: "Owner" or "Helper" until the person gives a name (PUT /me)."""
        return self.name or self.role.capitalize()


def get_session() -> Iterator[Session]:
    with db.sessions()() as session:
        yield session


SessionDep = Annotated[Session, Depends(get_session)]


def _google_name(claims: dict) -> str | None:
    name = " ".join(str(claims.get("name") or "").split())[:40].strip()
    return name or None


def current_user(
    session: SessionDep,
    creds: Annotated[HTTPAuthorizationCredentials | None, Depends(firebase_bearer)],
) -> User:
    """The signed-in app user, created on the first call. Needs no membership (GET /me, POST /shops/join)."""
    if creds is None:
        raise UNAUTHENTICATED
    try:
        claims = firebase_tokens.get(creds.credentials, verify_firebase_token)
    except BadToken:
        raise UNAUTHENTICATED from None
    uid = claims.get("uid") or claims.get("sub")
    if not uid:
        raise UNAUTHENTICATED
    user = session.get(User, uid)
    if user is None:
        user = User(id=uid, name=_google_name(claims))
        session.add(user)
        session.commit()
    elif user.name is None and _google_name(claims):
        # The seeded owner signing in with Google for the first time.
        user.name = _google_name(claims)
        session.commit()
    return user


def _member(session: Session, user: User, via: Literal["app", "worker"]) -> Member:
    membership = session.get(Membership, user.id)
    if membership is None:
        raise NOT_MEMBER
    return Member(user_id=user.id, name=user.name, shop_id=membership.shop_id, role=membership.role, via=via)


def current_member(session: SessionDep, user: Annotated[User, Depends(current_user)]) -> Member:
    return _member(session, user, "app")


def current_owner(member: Annotated[Member, Depends(current_member)]) -> Member:
    if member.role != "owner":
        raise OWNER_ONLY
    return member


def worker_member(
    session: SessionDep,
    user_id: VVUser,
    creds: Annotated[HTTPAuthorizationCredentials | None, Depends(worker_bearer)],
) -> Member:
    """The person in the room, as the worker says, after checking that it really is the worker."""
    if not settings.worker_auth_dev:
        if creds is None:
            raise UNAUTHENTICATED
        try:
            worker_tokens.get(creds.credentials, verify_worker_token)
        except BadToken:
            raise UNAUTHENTICATED from None
    user = session.get(User, user_id)
    if user is None:
        raise NOT_MEMBER
    return _member(session, user, "worker")


def approval_reader(
    session: SessionDep,
    user_id: VVUserOptional = None,
    app_creds: Annotated[HTTPAuthorizationCredentials | None, Depends(firebase_bearer)] = None,
    worker_creds: Annotated[HTTPAuthorizationCredentials | None, Depends(worker_bearer)] = None,
) -> Member:
    """GET /approvals/{id}: the worker (with X-VV-User) polling, or the owner opening S20."""
    if user_id is not None:
        return worker_member(session, user_id, worker_creds)
    return current_owner(current_member(session, current_user(session, app_creds)))


AppUser = Annotated[User, Depends(current_user)]
AppMember = Annotated[Member, Depends(current_member)]
Owner = Annotated[Member, Depends(current_owner)]
WorkerMember = Annotated[Member, Depends(worker_member)]
ApprovalReader = Annotated[Member, Depends(approval_reader)]
