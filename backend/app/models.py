"""The ledger's tables (owner: Khushbu).

Money is NUMERIC(12, 2) and comes out as Decimal. Stock is a whole number.

The ledger is append-only: `txns`, `txn_lines`, `stock_moves` and `credit_moves` are never updated or
deleted (Postgres triggers refuse it, see app/db.py). A mistake is fixed by a reversal entry (D3). Dues
and stock are sums of moves, read through the views `customer_dues` and `product_stock`. A held sale
waits on its `approvals` row and touches the ledger only when the owner approves, so a pending sale
never needs deleting.
"""
from datetime import datetime
from decimal import Decimal

from sqlalchemy import (
    CheckConstraint,
    DateTime,
    ForeignKey,
    Integer,
    Numeric,
    String,
    Text,
    UniqueConstraint,
    column,
    func,
    table,
)
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column

MONEY = Numeric(12, 2)


class Base(DeclarativeBase):
    pass


def _now() -> Mapped[datetime]:
    return mapped_column(DateTime(timezone=True), server_default=func.now(), nullable=False)


class Shop(Base):
    __tablename__ = "shops"

    id: Mapped[str] = mapped_column(String(64), primary_key=True)
    name: Mapped[str] = mapped_column(Text)
    code: Mapped[str] = mapped_column(String(6), unique=True)
    default_credit_limit: Mapped[Decimal] = mapped_column(MONEY)
    timezone: Mapped[str] = mapped_column(Text, default="Asia/Kolkata")


class User(Base):
    """One per Firebase account; id is the Firebase uid. Created on the first GET /me."""

    __tablename__ = "users"

    id: Mapped[str] = mapped_column(String(128), primary_key=True)
    name: Mapped[str | None] = mapped_column(String(40), comment="Given by the person (PUT /me), never seeded")
    created_at: Mapped[datetime] = _now()


class Membership(Base):
    """One account = one role in one shop (D24): user_id is the primary key."""

    __tablename__ = "memberships"
    __table_args__ = (CheckConstraint("role IN ('owner', 'helper')", name="role_known"),)

    user_id: Mapped[str] = mapped_column(ForeignKey("users.id"), primary_key=True)
    shop_id: Mapped[str] = mapped_column(ForeignKey("shops.id"))
    role: Mapped[str] = mapped_column(String(10))
    created_at: Mapped[datetime] = _now()


class JoinAttempt(Base):
    __tablename__ = "join_attempts"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    ok: Mapped[bool]
    at: Mapped[datetime] = _now()


class Device(Base):
    """FCM tokens; several per account (R12)."""

    __tablename__ = "devices"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    fcm_token: Mapped[str] = mapped_column(Text, unique=True)
    updated_at: Mapped[datetime] = _now()


class Customer(Base):
    __tablename__ = "customers"

    id: Mapped[str] = mapped_column(String(64), primary_key=True)
    shop_id: Mapped[str] = mapped_column(ForeignKey("shops.id"), index=True)
    name: Mapped[str] = mapped_column(Text)
    credit_limit: Mapped[Decimal] = mapped_column(MONEY)
    added_by: Mapped[str | None] = mapped_column(
        ForeignKey("users.id"), comment="Set when add_customer created it; null for the seed"
    )
    created_at: Mapped[datetime] = _now()


class CustomerAlias(Base):
    """What people may say for a customer, any script. No folded alias points to two customers."""

    __tablename__ = "customer_aliases"
    __table_args__ = (UniqueConstraint("shop_id", "folded", name="customer_alias_once_per_shop"),)

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    shop_id: Mapped[str] = mapped_column(ForeignKey("shops.id"))
    customer_id: Mapped[str] = mapped_column(ForeignKey("customers.id"), index=True)
    alias: Mapped[str] = mapped_column(Text)
    folded: Mapped[str] = mapped_column(Text, comment="app.text.fold(alias)")
    script: Mapped[str] = mapped_column(String(8), comment="latin, hi, ta, te, or name")


class Product(Base):
    __tablename__ = "products"
    __table_args__ = (CheckConstraint("unit_price > 0", name="price_positive"),)

    id: Mapped[str] = mapped_column(String(64), primary_key=True)
    shop_id: Mapped[str] = mapped_column(ForeignKey("shops.id"), index=True)
    name: Mapped[str] = mapped_column(Text)
    unit_price: Mapped[Decimal] = mapped_column(MONEY, comment="List price; prices only ever come from here")
    reorder_level: Mapped[int] = mapped_column(Integer)
    created_at: Mapped[datetime] = _now()


class ProductAlias(Base):
    __tablename__ = "product_aliases"
    __table_args__ = (UniqueConstraint("shop_id", "folded", name="product_alias_once_per_shop"),)

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    shop_id: Mapped[str] = mapped_column(ForeignKey("shops.id"))
    product_id: Mapped[str] = mapped_column(ForeignKey("products.id"), index=True)
    alias: Mapped[str] = mapped_column(Text)
    folded: Mapped[str] = mapped_column(Text)
    script: Mapped[str] = mapped_column(String(8))


class Txn(Base):
    """One master ledger entry. Append-only."""

    __tablename__ = "txns"
    __table_args__ = (
        CheckConstraint("kind IN ('opening', 'sale', 'payment', 'restock', 'reversal')", name="kind_known"),
        CheckConstraint("payment IS NULL OR payment IN ('cash', 'credit')", name="payment_known"),
        UniqueConstraint("shop_id", "draft_id", name="draft_saved_once"),
    )

    id: Mapped[str] = mapped_column(String(64), primary_key=True)
    shop_id: Mapped[str] = mapped_column(ForeignKey("shops.id"), index=True)
    kind: Mapped[str] = mapped_column(String(10))
    customer_id: Mapped[str | None] = mapped_column(ForeignKey("customers.id"))
    payment: Mapped[str | None] = mapped_column(String(6))
    total: Mapped[Decimal] = mapped_column(MONEY, default=Decimal("0.00"))
    entered_by: Mapped[str | None] = mapped_column(ForeignKey("users.id"), comment="Null for the opening entry")
    approved_by: Mapped[str | None] = mapped_column(ForeignKey("users.id"))
    approval_id: Mapped[str | None] = mapped_column(ForeignKey("approvals.id"))
    draft_id: Mapped[str | None] = mapped_column(String(64), comment="Idempotency key from the worker")
    reverses_txn_id: Mapped[str | None] = mapped_column(
        ForeignKey("txns.id"), unique=True, comment="Set on a reversal; an entry is undone at most once"
    )
    at: Mapped[datetime] = _now()


class TxnLine(Base):
    """A sale's or restock's items, with the prices used. Append-only."""

    __tablename__ = "txn_lines"
    __table_args__ = (CheckConstraint("qty >= 1", name="qty_whole_and_positive"),)

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    txn_id: Mapped[str] = mapped_column(ForeignKey("txns.id"), index=True)
    product_id: Mapped[str] = mapped_column(ForeignKey("products.id"))
    name: Mapped[str] = mapped_column(Text, comment="As it was called when saved")
    qty: Mapped[int] = mapped_column(Integer)
    unit_price: Mapped[Decimal] = mapped_column(MONEY)
    line_total: Mapped[Decimal] = mapped_column(MONEY)


class StockMove(Base):
    """Signed change to one product's stock. Append-only; stock = the sum."""

    __tablename__ = "stock_moves"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    txn_id: Mapped[str] = mapped_column(ForeignKey("txns.id"), index=True)
    product_id: Mapped[str] = mapped_column(ForeignKey("products.id"), index=True)
    delta: Mapped[int] = mapped_column(Integer)


class CreditMove(Base):
    """Signed change to one customer's due: + credit sale, - payment. Append-only; due = the sum."""

    __tablename__ = "credit_moves"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    txn_id: Mapped[str] = mapped_column(ForeignKey("txns.id"), index=True)
    customer_id: Mapped[str] = mapped_column(ForeignKey("customers.id"), index=True)
    delta: Mapped[Decimal] = mapped_column(MONEY)


class Approval(Base):
    """A helper's held sale (contract 4). The only ledger-side table whose rows change status."""

    __tablename__ = "approvals"
    __table_args__ = (
        CheckConstraint("status IN ('pending', 'approved', 'rejected', 'expired')", name="status_known"),
        CheckConstraint("payment IN ('cash', 'credit')", name="approval_payment_known"),
        UniqueConstraint("shop_id", "draft_id", name="draft_held_once"),
    )

    id: Mapped[str] = mapped_column(String(64), primary_key=True)
    shop_id: Mapped[str] = mapped_column(ForeignKey("shops.id"), index=True)
    draft_id: Mapped[str] = mapped_column(String(64))
    helper_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    customer_id: Mapped[str | None] = mapped_column(ForeignKey("customers.id"))
    payment: Mapped[str] = mapped_column(String(6))
    total: Mapped[Decimal] = mapped_column(MONEY)
    lines: Mapped[list] = mapped_column(JSONB, comment="Priced lines as commit would save them")
    reasons: Mapped[list] = mapped_column(JSONB)
    status: Mapped[str] = mapped_column(String(10), default="pending")
    held_at: Mapped[datetime] = _now()
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    decided_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    decided_by: Mapped[str | None] = mapped_column(ForeignKey("users.id"))


# The two views app/db.py creates, for reading in queries (never written).
customer_dues = table("customer_dues", column("customer_id", String), column("shop_id", String), column("due", MONEY))
product_stock = table("product_stock", column("product_id", String), column("shop_id", String), column("stock", Integer))
