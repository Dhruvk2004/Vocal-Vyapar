"""CORS for the app's web build (hosted at https://vocalvyapar.web.app). A browser asks first (a preflight,
OPTIONS with no token); only the app's own origins and local testing get an answer it accepts.
"""
import pytest
from fastapi.testclient import TestClient

from app.main import app
from app.settings import Settings

client = TestClient(app)

ALLOWED = [
    "https://vocalvyapar.web.app",
    "https://vocalvyapar.firebaseapp.com",
    "http://localhost:5000",
    "http://localhost",
    "http://127.0.0.1:8081",
]
REFUSED = [
    "https://evil.example",
    "http://vocalvyapar.web.app",  # not https
    "https://vocalvyapar.web.app.evil.example",
    "http://localhost.evil.example",
    "http://localhost:5000/extra",
    "https://localhost:5000",  # local testing is plain http only
]


def preflight(origin, method="GET", headers="authorization"):
    return client.options(
        "/me",
        headers={"Origin": origin, "Access-Control-Request-Method": method, "Access-Control-Request-Headers": headers},
    )


@pytest.mark.parametrize("origin", ALLOWED)
def test_a_preflight_from_an_allowed_origin_is_answered_without_sign_in(origin):
    response = preflight(origin)
    assert response.status_code == 200, response.text
    assert response.headers["access-control-allow-origin"] == origin
    assert {m.strip() for m in response.headers["access-control-allow-methods"].split(",")} == {"GET", "POST", "PUT", "OPTIONS"}
    assert {h.strip().lower() for h in response.headers["access-control-allow-headers"].split(",")} >= {"authorization", "content-type"}
    assert "access-control-allow-credentials" not in response.headers  # a Bearer header, no cookies


@pytest.mark.parametrize("origin", REFUSED)
def test_a_preflight_from_any_other_origin_gets_no_allow_origin(origin):
    response = preflight(origin)
    assert "access-control-allow-origin" not in response.headers


def test_a_method_the_app_never_uses_is_refused():
    response = preflight("https://vocalvyapar.web.app", method="DELETE")
    assert response.status_code == 400


def test_a_real_call_from_the_web_app_still_needs_sign_in_and_carries_the_header():
    response = client.get("/me", headers={"Origin": "https://vocalvyapar.web.app"})
    assert (response.status_code, response.json()) == (401, {"detail": "unauthenticated"})
    assert response.headers["access-control-allow-origin"] == "https://vocalvyapar.web.app"


def test_a_real_call_from_another_origin_gets_no_header():
    response = client.get("/me", headers={"Origin": "https://evil.example"})
    assert response.status_code == 401
    assert "access-control-allow-origin" not in response.headers


def test_the_origins_come_from_cors_origins_comma_separated(monkeypatch):
    monkeypatch.setenv("CORS_ORIGINS", " https://a.example ,https://b.example,, ")
    assert Settings().cors_origin_list == ["https://a.example", "https://b.example"]


def test_the_default_origins_are_the_two_firebase_hosting_sites():
    assert Settings(_env_file=None).cors_origin_list == [
        "https://vocalvyapar.web.app",
        "https://vocalvyapar.firebaseapp.com",
    ]
