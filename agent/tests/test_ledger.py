"""Unit tests for contract-2 worker authentication and transport."""

import asyncio
import base64
import json

from google.auth.exceptions import DefaultCredentialsError
import httpx
import pytest

from vv_agent.ledger import GoogleIdTokenProvider, LedgerApiError, LedgerClient


def _token(expiry: int) -> str:
    payload = base64.urlsafe_b64encode(json.dumps({"exp": expiry}).encode()).decode().rstrip("=")
    return f"header.{payload}.signature"


def test_google_id_token_is_cached_until_near_expiry():
    async def run() -> None:
        calls: list[str] = []

        def fetch(audience: str) -> str:
            calls.append(audience)
            return _token(3_600)

        provider = GoogleIdTokenProvider("https://ledger.example", fetch=fetch, now=lambda: 1_000)

        assert await provider() == _token(3_600)
        assert await provider() == _token(3_600)
        assert calls == ["https://ledger.example"]

    asyncio.run(run())


def test_post_tool_sends_worker_identity_headers_and_body():
    async def run() -> None:
        async def handler(request: httpx.Request) -> httpx.Response:
            assert request.url == "https://ledger.example/tools/lookup_customer"
            assert request.headers["Authorization"] == "Bearer vm-id-token"
            assert request.headers["X-VV-User"] == "uid-ramu"
            assert json.loads(request.content) == {"name": "Meena didi"}
            return httpx.Response(200, json={"matches": []})

        async def token() -> str:
            return "vm-id-token"

        async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as http:
            ledger = LedgerClient("https://ledger.example/", "uid-ramu", token, client=http)
            assert await ledger.post_tool("lookup_customer", {"name": "Meena didi"}) == {"matches": []}

    asyncio.run(run())


def test_post_tool_sends_product_names_as_a_batch():
    async def run() -> None:
        names = ["பார்லே ஜி", "నీళ్ల బాటిల్"]

        async def handler(request: httpx.Request) -> httpx.Response:
            assert request.url == "https://ledger.example/tools/lookup_product"
            assert json.loads(request.content) == {"names": names}
            return httpx.Response(200, json={"results": []})

        async def token() -> str:
            return "vm-id-token"

        async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as http:
            ledger = LedgerClient("https://ledger.example", "uid-ramu", token, client=http)
            assert await ledger.post_tool("lookup_product", {"names": names}) == {"results": []}

    asyncio.run(run())


def test_post_calculate_total_preserves_item_order_and_spoken_price_string():
    async def run() -> None:
        items = [
            {"product_id": "p-water-1l", "qty": 2},
            {"product_id": "p-parleg", "qty": 1, "unit_price": "12.50"},
        ]
        result = {
            "items": [
                {
                    "product_id": "p-water-1l",
                    "name": "Water bottle 1 L",
                    "qty": 2,
                    "unit_price": "20.00",
                    "line_total": "40.00",
                },
                {
                    "product_id": "p-parleg",
                    "name": "Parle-G",
                    "qty": 1,
                    "unit_price": "12.50",
                    "line_total": "12.50",
                },
            ],
            "total": "52.50",
        }

        async def handler(request: httpx.Request) -> httpx.Response:
            assert request.url == "https://ledger.example/tools/calculate_total"
            assert json.loads(request.content) == {"items": items}
            return httpx.Response(200, json=result)

        async def token() -> str:
            return "vm-id-token"

        async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as http:
            ledger = LedgerClient("https://ledger.example", "uid-ramu", token, client=http)
            assert await ledger.post_tool("calculate_total", {"items": items}) == result

    asyncio.run(run())


def test_post_check_rules_sends_the_complete_sale_and_payment():
    async def run() -> None:
        body = {
            "customer_id": "c-meena",
            "items": [{"product_id": "p-water-1l", "qty": 2}],
            "payment": "credit",
        }
        result = {
            "needs_approval": False,
            "reasons": [],
            "warnings": [],
            "total": "40.00",
            "due_after": "590.00",
            "credit_limit": "600.00",
            "over_by": None,
        }

        async def handler(request: httpx.Request) -> httpx.Response:
            assert request.url == "https://ledger.example/tools/check_rules"
            assert json.loads(request.content) == body
            return httpx.Response(200, json=result)

        async def token() -> str:
            return "vm-id-token"

        async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as http:
            ledger = LedgerClient("https://ledger.example", "uid-ramu", token, client=http)
            assert await ledger.post_tool("check_rules", body) == result

    asyncio.run(run())


def test_post_tool_exposes_only_contract_error_code():
    async def run() -> None:
        async def handler(_: httpx.Request) -> httpx.Response:
            return httpx.Response(409, json={"detail": "confirm_duplicate"})

        async def token() -> str:
            return "vm-id-token"

        async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as http:
            ledger = LedgerClient("https://ledger.example", "uid-ramu", token, client=http)
            with pytest.raises(LedgerApiError, match="confirm_duplicate") as error:
                await ledger.post_tool("commit", {"draft_id": "d-1"})
            assert error.value.status_code == 409

    asyncio.run(run())


def test_get_approval_uses_worker_identity_and_returns_approval_detail():
    async def run() -> None:
        detail = {"id": "approval-1", "draft_id": "draft-1", "status": "pending"}

        async def handler(request: httpx.Request) -> httpx.Response:
            assert request.method == "GET"
            assert request.url == "https://ledger.example/approvals/approval-1"
            assert request.headers["Authorization"] == "Bearer vm-id-token"
            assert request.headers["X-VV-User"] == "uid-ramu"
            return httpx.Response(200, json=detail)

        async def token() -> str:
            return "vm-id-token"

        async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as http:
            ledger = LedgerClient("https://ledger.example", "uid-ramu", token, client=http)
            assert await ledger.get_approval("approval-1") == detail

    asyncio.run(run())


def test_google_auth_failure_becomes_ledger_unavailable():
    async def run() -> None:
        async def token() -> str:
            raise DefaultCredentialsError("credentials unavailable")

        async with httpx.AsyncClient() as http:
            ledger = LedgerClient("https://ledger.example", "uid-ramu", token, client=http)
            with pytest.raises(LedgerApiError, match="ledger_unavailable"):
                await ledger.post_tool("lookup_customer", {"name": "Meena didi"})

    asyncio.run(run())
