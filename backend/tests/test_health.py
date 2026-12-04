from fastapi.testclient import TestClient

from app import db
from app.main import app

client = TestClient(app)


def test_health_says_the_database_answers(monkeypatch):
    monkeypatch.setattr(db, "ping", lambda: None)
    response = client.get("/health")
    assert (response.status_code, response.json()) == (200, {"status": "ok", "database": "ok"})


def test_health_is_503_when_the_database_does_not_answer(monkeypatch):
    def down():
        raise OSError("no route")

    monkeypatch.setattr(db, "ping", down)
    response = client.get("/health")
    assert (response.status_code, response.json()) == (503, {"status": "ok", "database": "unreachable"})


def test_the_password_goes_into_the_url_from_its_own_setting(monkeypatch):
    from pydantic import SecretStr

    from app.settings import settings

    monkeypatch.setattr(settings, "database_url", "postgresql+psycopg://ledger@/vocal_vyapar?host=/cloudsql/p:r:i")
    monkeypatch.setattr(settings, "db_password", SecretStr("made-up"))
    url = db._default_url()
    assert (url.username, url.password, url.database, url.query["host"]) == ("ledger", "made-up", "vocal_vyapar", "/cloudsql/p:r:i")
    assert "made-up" not in repr(url)


def test_every_answer_says_how_long_the_api_took(caplog):
    import logging
    import re

    log = logging.getLogger("vv.requests")
    log.addHandler(caplog.handler)
    try:
        response = client.get("/openapi.json?token=secret-looking")
    finally:
        log.removeHandler(caplog.handler)
    assert re.fullmatch(r"app;dur=\d+\.\d", response.headers["Server-Timing"])
    assert re.fullmatch(r"GET /openapi.json 200 \d+\.\dms", caplog.records[-1].getMessage())
    assert "secret-looking" not in caplog.text
