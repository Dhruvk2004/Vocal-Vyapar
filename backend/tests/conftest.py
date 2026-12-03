"""Shared fixtures. Database tests run against real Postgres (the append-only triggers need it):
TEST_DATABASE_URL, default the local `vocal_vyapar_test`. Without Postgres they are skipped, saying why.
"""
import os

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
        # Reset keeps accounts on purpose (a helper stays joined); each test starts with none.
        session.execute(text("TRUNCATE users CASCADE"))
        seed.reset(session, seed.read_seed())
    with maker() as session:
        yield session
