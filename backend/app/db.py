"""Database connection and set-up. `python -m app.db init` (from backend/) creates everything; running it
again changes nothing.
"""
import sys
from functools import lru_cache

from sqlalchemy import Engine, create_engine, text
from sqlalchemy.engine import URL, make_url
from sqlalchemy.orm import Session, sessionmaker

from app.models import Base
from app.settings import settings

APPEND_ONLY_TABLES = ("txns", "txn_lines", "stock_moves", "credit_moves")

_GUARDS = [
    """
    CREATE OR REPLACE FUNCTION vv_append_only() RETURNS trigger LANGUAGE plpgsql AS $$
    BEGIN
        RAISE EXCEPTION 'append_only: % rows are never changed or deleted; write a reversal entry', TG_TABLE_NAME
            USING ERRCODE = 'restrict_violation';
    END $$
    """,
    *(
        sql
        for table in APPEND_ONLY_TABLES
        for sql in (
            f"DROP TRIGGER IF EXISTS {table}_append_only ON {table}",
            f"CREATE TRIGGER {table}_append_only BEFORE UPDATE OR DELETE ON {table} "
            "FOR EACH ROW EXECUTE FUNCTION vv_append_only()",
        )
    ),
    """
    CREATE OR REPLACE VIEW customer_dues AS
    SELECT c.id AS customer_id, c.shop_id, COALESCE(SUM(m.delta), 0)::numeric(12, 2) AS due
    FROM customers c LEFT JOIN credit_moves m ON m.customer_id = c.id
    GROUP BY c.id, c.shop_id
    """,
    """
    CREATE OR REPLACE VIEW product_stock AS
    SELECT p.id AS product_id, p.shop_id, COALESCE(SUM(m.delta), 0)::integer AS stock
    FROM products p LEFT JOIN stock_moves m ON m.product_id = p.id
    GROUP BY p.id, p.shop_id
    """,
]


def _default_url() -> URL:
    url = make_url(settings.database_url)
    if settings.db_password is not None:
        url = url.set(password=settings.db_password.get_secret_value())
    return url


@lru_cache
def engine(url: str | None = None) -> Engine:
    return create_engine(url or _default_url(), pool_pre_ping=True, pool_size=5, max_overflow=5)


def ping() -> None:
    """Raises if the database can't be reached (used by /health)."""
    with engine().connect() as conn:
        conn.execute(text("SELECT 1"))


def sessions(url: str | None = None) -> sessionmaker[Session]:
    return sessionmaker(engine(url), expire_on_commit=False)


def init(url: str | None = None) -> None:
    """Tables, append-only triggers and the two views. Safe to run again."""
    eng = engine(url)
    Base.metadata.create_all(eng)
    with eng.begin() as conn:
        for sql in _GUARDS:
            conn.execute(text(sql))


if __name__ == "__main__":
    if sys.argv[1:] != ["init"]:
        sys.exit("usage: python -m app.db init")
    init()
    print("database ready")
