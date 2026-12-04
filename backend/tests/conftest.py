"""Shared fixtures. Database tests run against real Postgres (the append-only triggers need it):
TEST_DATABASE_URL, default the local `vocal_vyapar_test`. Without Postgres they are skipped, saying why.
"""
import os
import time

import pytest
from sqlalchemy import create_engine, text
from sqlalchemy.engine import make_url
from sqlalchemy.exc import OperationalError

TEST_DATABASE_URL = os.environ.get("TEST_DATABASE_URL", "postgresql+psycopg:///vocal_vyapar_test")


@pytest.fixture(scope="session")
def db_url() -> str:
    if not make_url(TEST_DATABASE_URL).database.endswith("_test"):
        pytest.exit("TEST_DATABASE_URL must name a database ending in _test: the tests empty it")
    try:
        with create_engine(TEST_DATABASE_URL).connect() as conn:
            conn.execute(text("DROP SCHEMA public CASCADE"))
            conn.execute(text("CREATE SCHEMA public"))
            conn.commit()
    except OperationalError:
        pytest.skip(f"no Postgres at {TEST_DATABASE_URL} (see backend/README.md)")
    from app import db

    db.init(TEST_DATABASE_URL)
    return TEST_DATABASE_URL


@pytest.fixture
def seeded(db_url):
    """A session on a database reset to the seed. Commit inside the test if it needs to."""
    from app import db, seed

    maker = db.sessions(db_url)
    with maker.begin() as session:
        # Reset keeps accounts on purpose (a helper stays joined), and shops; each test starts with
        # neither, so a second shop or a user made by one test never leaks into the next.
        session.execute(text("TRUNCATE users, shops CASCADE"))
        seed.reset(session, seed.read_seed())
    with maker() as session:
        yield session


def _seed_owner() -> str:
    from app import seed

    return seed.read_seed()["owner"]["user_id"]


OWNER_UID = _seed_owner()
LATER = time.time() + 3600
TOKENS = {
    "owner-email": {"uid": OWNER_UID, "exp": LATER},
    "owner-google": {"uid": OWNER_UID, "name": "  Mohan   Lal ", "exp": LATER},
    "ramu": {"uid": "uid-ramu", "exp": LATER},
    "stranger": {"uid": "uid-stranger", "name": "Stranger Danger", "exp": LATER},
}
WORKER_TOKENS = {
    "worker": {"email": "worker@vocalvyapar.iam.gserviceaccount.com", "email_verified": True, "exp": LATER},
}


def call(client, method, path, body=None, token=None, headers=None):
    h = dict(headers or {})
    if token:
        h["Authorization"] = f"Bearer {token}"
    return client.request(method, path, json=body, headers=h)


@pytest.fixture
def api(seeded, db_url, monkeypatch):
    """A client on the seeded test database, with the token checks swapped for fakes (TOKENS).
    Ramu is a helper; the stranger has no shop."""
    from fastapi.testclient import TestClient

    from app import db, deps
    from app.main import app
    from app.models import Membership, User

    seeded.add(User(id="uid-ramu", name="Ramu"))
    seeded.flush()
    seeded.add(Membership(user_id="uid-ramu", shop_id="shop-demo", role="helper"))
    seeded.commit()

    calls = {"firebase": 0, "worker": 0}

    def fake_firebase(token):
        calls["firebase"] += 1
        if token not in TOKENS:
            raise deps.BadToken("bad")
        return TOKENS[token]

    def fake_worker(token):
        calls["worker"] += 1
        if token not in WORKER_TOKENS:
            raise deps.BadToken("bad")
        return WORKER_TOKENS[token]

    monkeypatch.setattr(deps, "verify_firebase_token", fake_firebase)
    monkeypatch.setattr(deps, "verify_worker_token", fake_worker)
    deps.firebase_tokens.clear()
    deps.worker_tokens.clear()
    maker = db.sessions(db_url)

    def test_session():
        with maker() as session:
            yield session

    app.dependency_overrides[deps.get_session] = test_session
    client = TestClient(app)
    client.calls = calls
    client.db = maker
    client.call = lambda *args, **kwargs: call(client, *args, **kwargs)
    # A tool call from the worker, acting for Ramu (the helper) unless another user is given.
    client.tool = lambda name, body, user="uid-ramu": call(client, "POST", f"/tools/{name}", body, "worker", {"X-VV-User": user})
    yield client
    app.dependency_overrides.clear()


