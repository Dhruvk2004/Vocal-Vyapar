"""LiveKit tokens for the app (contract 3 steps 2–5, R1–R3, R7).

Every sitting gets a new room, because LiveKit dispatches an agent only when a room is created. The token
lets one person into that one room with the microphone only (no data messages, R7), for 10 minutes, and
carries the agent dispatch: the worker `vocal-vyapar-agent` with metadata {user_id, shop_id, role,
language}. Only the server sets these; the phone holds no secret and cannot change its role or shop.
"""
import json
import secrets
import string
import threading
import time
from collections import deque
from dataclasses import dataclass
from datetime import timedelta

from livekit import api
from livekit.protocol.agent_dispatch import RoomAgentDispatch
from livekit.protocol.room import RoomConfiguration

from app.settings import settings

TOKEN_TTL = timedelta(minutes=10)
ROOM_SUFFIX = string.ascii_lowercase + string.digits


class NotConfigured(Exception):
    """LIVEKIT_URL, LIVEKIT_API_KEY or LIVEKIT_API_SECRET is missing."""


@dataclass(frozen=True)
class RoomToken:
    url: str
    token: str
    room: str


def new_room_name(shop_id: str, user_id: str) -> str:
    """vv-<shop_id>-<user_id>-<6 random characters> (R3): never reused."""
    return f"vv-{shop_id}-{user_id}-{''.join(secrets.choice(ROOM_SUFFIX) for _ in range(6))}"


def room_token(*, user_id: str, shop_id: str, role: str, language: str) -> RoomToken:
    if not (settings.livekit_url and settings.livekit_api_key and settings.livekit_api_secret):
        raise NotConfigured
    room = new_room_name(shop_id, user_id)
    metadata = json.dumps({"user_id": user_id, "shop_id": shop_id, "role": role, "language": language})
    token = (
        api.AccessToken(settings.livekit_api_key.get_secret_value(), settings.livekit_api_secret.get_secret_value())
        .with_identity(user_id)
        .with_ttl(TOKEN_TTL)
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
        .with_room_config(
            RoomConfiguration(agents=[RoomAgentDispatch(agent_name=settings.livekit_agent_name, metadata=metadata)])
        )
        .to_jwt()
    )
    return RoomToken(url=settings.livekit_url, token=token, room=room)


class RateLimit:
    """At most `limit` calls per `window` seconds for each user, kept in this instance's memory.

    Enough for one Cloud Run instance; with more instances each keeps its own count.
    """

    def __init__(self, limit: int, window: float) -> None:
        self.limit, self.window = limit, window
        self._lock = threading.Lock()
        self._calls: dict[str, deque[float]] = {}

    def allow(self, key: str) -> bool:
        now = time.monotonic()
        with self._lock:
            calls = self._calls.setdefault(key, deque())
            while calls and calls[0] <= now - self.window:
                calls.popleft()
            if len(calls) >= self.limit:
                return False
            calls.append(now)
            return True

    def clear(self) -> None:
        with self._lock:
            self._calls.clear()


token_requests = RateLimit(limit=10, window=60)
