"""Dev-only LiveKit helpers for the app (owner: Dhruv). Never shipped in the app.

Reads LIVEKIT_URL / LIVEKIT_API_KEY / LIVEKIT_API_SECRET from the repo's gitignored .env (or the
environment) and mints tokens shaped like the real `POST /livekit/token` (contract 3, R1-R5), so
the app can join a real LiveKit Cloud room before the Ledger API's route exists.
"""
from __future__ import annotations

import json
import os
import secrets
import string
from dataclasses import dataclass
from datetime import datetime, timedelta
from pathlib import Path

from dotenv import load_dotenv
from livekit import api

REPO_ROOT = Path(__file__).resolve().parents[2]
AGENT_NAME = "vocal-vyapar-agent"
EVENTS_TOPIC = "agent-events"
LANGUAGES = ("hi", "ta", "te", "en")
TOKEN_TTL = timedelta(minutes=10)


@dataclass(frozen=True)
class LiveKitKeys:
    url: str
    key: str
    secret: str

    def __repr__(self) -> str:  # never print the secret
        return f"LiveKitKeys(url={self.url!r}, key=***, secret=***)"


def load_keys(env_file: Path | None = None) -> LiveKitKeys:
    """The project's LiveKit keys. Raises SystemExit with a clear message if one is missing."""
    load_dotenv(env_file or REPO_ROOT / ".env", override=False)
    url, key, secret = (os.environ.get(n, "").strip() for n in ("LIVEKIT_URL", "LIVEKIT_API_KEY", "LIVEKIT_API_SECRET"))
    missing = [n for n, v in (("LIVEKIT_URL", url), ("LIVEKIT_API_KEY", key), ("LIVEKIT_API_SECRET", secret)) if not v]
    if missing:
        raise SystemExit(f"Missing in .env: {', '.join(missing)} (see .env.example)")
    if not url.startswith("wss://"):
        raise SystemExit("LIVEKIT_URL must start with wss://")
    return LiveKitKeys(url, key, secret)


def new_room_name(shop_id: str = "dev", user_id: str = "dev") -> str:
    """`vv-<shop_id>-<user_id>-<6 random>` like the real route (R3): a new room every sitting."""
    tail = "".join(secrets.choice(string.ascii_lowercase + string.digits) for _ in range(6))
    return f"vv-{shop_id}-{user_id}-{tail}"


def app_token(
    keys: LiveKitKeys,
    *,
    room: str,
    identity: str,
    language: str = "hi",
    role: str = "owner",
    shop_id: str = "dev",
    dispatch: bool = False,
    ttl: timedelta = TOKEN_TTL,
) -> str:
    """The phone's token, as the real route builds it: join this room only, microphone only, no
    data publishing (R7), 10-minute expiry. With [dispatch] it also asks LiveKit to send the real
    worker, with the same metadata the route sets (R1)."""
    if language not in LANGUAGES:
        raise ValueError(f"language must be one of {LANGUAGES}")
    token = (
        api.AccessToken(keys.key, keys.secret)
        .with_identity(identity)
        .with_name(identity)
        .with_ttl(ttl)
        .with_grants(
            api.VideoGrants(
                room_join=True,
                room=room,
                can_publish=True,
                can_subscribe=True,
                can_publish_data=False,
                can_publish_sources=["microphone"],
            )
        )
    )
    if dispatch:
        metadata = json.dumps({"user_id": identity, "shop_id": shop_id, "role": role, "language": language})
        token = token.with_room_config(
            api.RoomConfiguration(agents=[api.RoomAgentDispatch(agent_name=AGENT_NAME, metadata=metadata)])
        )
    return token.to_jwt()


def agent_token(keys: LiveKitKeys, *, room: str, identity: str = "replay-agent", kind: str = "agent") -> str:
    """The replay publisher's token: joins as an AGENT-kind participant and may publish data, like
    the worker. `kind="standard"` is for the negative test (events from a non-agent)."""
    return (
        api.AccessToken(keys.key, keys.secret)
        .with_identity(identity)
        .with_name("Vocal Vyapar (replay)")
        .with_kind(kind)
        .with_ttl(TOKEN_TTL)
        .with_grants(
            api.VideoGrants(room_join=True, room=room, can_publish=False, can_subscribe=False, can_publish_data=True)
        )
        .to_jwt()
    )


def token_answer(keys: LiveKitKeys, *, room: str, token: str) -> dict[str, str]:
    """The `{url, token, room}` answer of `POST /livekit/token`."""
    return {"url": keys.url, "token": token, "room": room}


def expires_at(ttl: timedelta = TOKEN_TTL) -> str:
    return (datetime.now() + ttl).strftime("%H:%M:%S")
