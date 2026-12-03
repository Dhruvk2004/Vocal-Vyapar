"""Who is calling. Declared here so /openapi.json shows how each route signs in.

Nothing is verified yet: every route still answers 501. PR 4 (backend/auth) fills these in:
- app routes check the Firebase ID token and load the membership (contract 3, D24);
- tool routes accept only a Google ID token of the worker's service account, then load the
  membership of `X-VV-User` (Q1). A local-only setting skips the token for dev (gap 6).
"""
from typing import Annotated

from fastapi import Depends, Header
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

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

AppCaller = Annotated[HTTPAuthorizationCredentials | None, Depends(firebase_bearer)]
WorkerToken = Annotated[HTTPAuthorizationCredentials | None, Depends(worker_bearer)]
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
