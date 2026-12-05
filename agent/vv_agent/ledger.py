"""Authenticated HTTP client for the Ledger API (contract 2).

Only this module knows how the agent authenticates to Cloud Run.  Tool methods
pass the user id from trusted LiveKit dispatch metadata; shop and role always
remain server-side membership data.
"""
from __future__ import annotations

import asyncio
import base64
import json
import os
import time
from collections.abc import Awaitable, Callable
from typing import Any
from urllib.parse import quote

from google.auth.exceptions import GoogleAuthError
import httpx

TokenProvider = Callable[[], Awaitable[str]]


class LedgerApiError(RuntimeError):
    """A safe, stable error code returned by the Ledger API or HTTP client."""

    def __init__(self, code: str, status_code: int | None = None) -> None:
        super().__init__(code)
        self.code = code
        self.status_code = status_code


def _jwt_expiry(token: str) -> float:
    """Read an ID token's untrusted expiry only to decide when to refresh it.

    Cloud Run verifies the signature. This worker never uses JWT contents for
    identity or authorization.
    """
    try:
        payload = token.split(".")[1]
        padded = payload + "=" * (-len(payload) % 4)
        return float(json.loads(base64.urlsafe_b64decode(padded)).get("exp", 0))
    except (IndexError, ValueError, json.JSONDecodeError, UnicodeDecodeError):
        return 0.0


def _fetch_google_id_token(audience: str) -> str:
    """Fetch an ID token from the VM's attached service account."""
    from google.auth.transport.requests import Request
    from google.oauth2 import id_token

    token = id_token.fetch_id_token(Request(), audience)
    if not isinstance(token, str) or not token:
        raise GoogleAuthError("Google ID token fetch returned no token")
    return token


class GoogleIdTokenProvider:
    """Caches the VM service-account ID token until shortly before expiry."""

    def __init__(
        self,
        audience: str,
        *,
        fetch: Callable[[str], str] = _fetch_google_id_token,
        now: Callable[[], float] = time.time,
    ) -> None:
        self._audience = audience
        self._fetch = fetch
        self._now = now
        self._token: str | None = None
        self._expires_at = 0.0
        self._lock = asyncio.Lock()

    async def __call__(self) -> str:
        async with self._lock:
            if self._token is not None and self._expires_at > self._now() + 60:
                return self._token

            token = await asyncio.to_thread(self._fetch, self._audience)
            self._token = token
            self._expires_at = _jwt_expiry(token)
            return token


class LedgerClient:
    """Posts worker tool calls to one Ledger API for one dispatched app user."""

    def __init__(
        self,
        base_url: str,
        user_id: str,
        token_provider: TokenProvider,
        *,
        client: httpx.AsyncClient | None = None,
    ) -> None:
        self._base_url = base_url.rstrip("/")
        self._user_id = user_id
        self._token_provider = token_provider
        self._client = client or httpx.AsyncClient(timeout=httpx.Timeout(10.0))
        self._owns_client = client is None

    @classmethod
    def from_environment(cls, user_id: str) -> "LedgerClient":
        base_url = os.environ.get("LEDGER_API_URL", "").strip()
        if not base_url:
            raise RuntimeError("LEDGER_API_URL is required for Ledger API tools")
        return cls(base_url, user_id, GoogleIdTokenProvider(base_url))

    async def post_tool(self, name: str, body: dict[str, Any]) -> dict[str, Any]:
        """Call one fixed contract-2 tool and return its JSON response."""
        return await self._request("POST", f"/tools/{name}", body)

    async def get_approval(self, approval_id: str) -> dict[str, Any]:
        """Read the status of an approval belonging to the dispatched user."""
        return await self._request("GET", f"/approvals/{quote(approval_id, safe='')}")

    async def _request(
        self,
        method: str,
        path: str,
        body: dict[str, Any] | None = None,
    ) -> dict[str, Any]:
        try:
            token = await self._token_provider()
            request_args: dict[str, Any] = {
                "headers": {
                    "Authorization": f"Bearer {token}",
                    "X-VV-User": self._user_id,
                }
            }
            if body is not None:
                request_args["json"] = body
            response = await self._client.request(
                method,
                f"{self._base_url}{path}",
                **request_args,
            )
        except (httpx.HTTPError, GoogleAuthError) as exc:
            raise LedgerApiError("ledger_unavailable") from exc

        if response.is_error:
            detail: object = None
            try:
                detail = response.json().get("detail")
            except (ValueError, AttributeError):
                pass
            code = detail if isinstance(detail, str) else f"http_{response.status_code}"
            raise LedgerApiError(code, response.status_code)

        try:
            result = response.json()
        except ValueError as exc:
            raise LedgerApiError("ledger_bad_response", response.status_code) from exc
        if not isinstance(result, dict):
            raise LedgerApiError("ledger_bad_response", response.status_code)
        return result

    async def aclose(self) -> None:
        if self._owns_client:
            await self._client.aclose()
