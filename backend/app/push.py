"""The owner's push when a helper's sale is held (contract 4, R12). Owner: Khushbu.

`plan` reads, inside the commit's request, every phone registered to the shop's owner and the words to show,
all from the ledger: "Ramu needs your OK" / "₹90.00 credit to Meena didi, ₹40.00 over the limit.". `deliver`
runs after the answer has gone back to the worker, so a held sale is never slowed down by FCM:
- one multicast through firebase-admin (the service account's FCM role, gap 8), data `{type: "approval",
  approval_id}` for the app, high priority, and a 2-minute time to live, so a phone that comes back later
  never gets an approval that has already expired (R10);
- tokens FCM says are gone (app uninstalled, signed out, another project) are deleted;
- any failure is logged and dropped: the sale is held either way, and the owner can open it from Today.
Tokens are never logged.
"""
import logging
import warnings
from dataclasses import dataclass
from datetime import timedelta

import firebase_admin
from firebase_admin import exceptions, messaging
from sqlalchemy import Engine, delete, select
from sqlalchemy.orm import Session

from app import approvals, rules
from app.models import Approval, Device, Membership
from app.settings import settings

log = logging.getLogger("vv.push")

TIME_TO_LIVE = timedelta(minutes=2)  # as long as the approval (R10)
GONE = (messaging.UnregisteredError, messaging.SenderIdMismatchError, exceptions.InvalidArgumentError)


@dataclass(frozen=True)
class Push:
    approval_id: str
    tokens: list[str]
    data: dict[str, str]
    title: str
    body: str


def _body(d: approvals.Detail) -> str:
    a = d.approval
    rupees = rules.rupees
    who = d.customer or "a walk-in customer"
    reason = a.reasons[0]
    if reason == "credit_over_limit" and d.over_by is not None:
        return f"{rupees(a.total)} credit to {who}, {rupees(d.over_by)} over the limit."
    if reason == "unknown_customer":
        return f"{rupees(a.total)} credit to {who}, a new customer."
    if reason == "unusual_rate":
        for line in d.lines:
            if abs(line.unit_price - line.list_price) > line.list_price * rules.UNUSUAL_RATE:
                money = f"{rupees(a.total)} cash from {who}" if a.payment == "cash" else f"{rupees(a.total)} credit to {who}"
                return f"{line.name} at {rupees(line.unit_price)} (list price {rupees(line.list_price)}): {money}."
    return f"{rupees(a.total)} {a.payment} for {who}."


def plan(session: Session, approval: Approval) -> Push | None:
    """What to send for a fresh hold, or None when the owner has no phone registered."""
    tokens = list(
        session.scalars(
            select(Device.fcm_token)
            .join(Membership, Membership.user_id == Device.user_id)
            .where(Membership.shop_id == approval.shop_id, Membership.role == "owner")
            .order_by(Device.id)
        )
    )
    if not tokens:
        return None
    d = approvals.detail(session, approval)
    return Push(
        approval_id=approval.id,
        tokens=tokens,
        data={"type": "approval", "approval_id": approval.id},
        title=f"{d.helper} needs your OK",
        body=_body(d),
    )


def message(p: Push) -> messaging.MulticastMessage:
    # The app registers FCM registration tokens (getToken). firebase-admin 7.8 marks `tokens` deprecated in
    # favour of `fids` (installation ids), which the app doesn't send; `tokens` still works, so its warning
    # is silenced here rather than changing contract 4.
    with warnings.catch_warnings():
        warnings.filterwarnings("ignore", message="MulticastMessage.tokens is deprecated", category=DeprecationWarning)
        return messaging.MulticastMessage(
            tokens=p.tokens,
            data=p.data,
            notification=messaging.Notification(title=p.title, body=p.body),
            android=messaging.AndroidConfig(priority="high", ttl=TIME_TO_LIVE),
        )


def _app() -> firebase_admin.App:
    try:
        return firebase_admin.get_app()
    except ValueError:  # first push since start: the service account's own credentials, no key file (D15)
        return firebase_admin.initialize_app(options={"projectId": settings.firebase_project_id})


def _send(p: Push) -> list[str]:
    """Sends one multicast; answers the tokens FCM says are gone."""
    answer = messaging.send_each_for_multicast(message(p), app=_app())
    return [
        token
        for token, sent in zip(p.tokens, answer.responses, strict=True)
        if not sent.success and isinstance(sent.exception, GONE)
    ]


def deliver(p: Push, bind: Engine) -> None:
    """Runs after the response. Never raises."""
    try:
        gone = _send(p)
    except Exception as error:  # noqa: BLE001 — an outage must never reach the caller
        log.warning("push for %s not sent: %s", p.approval_id, type(error).__name__)
        return
    if gone:
        try:
            with Session(bind) as session:
                session.execute(delete(Device).where(Device.fcm_token.in_(gone)))
                session.commit()
        except Exception as error:  # noqa: BLE001
            log.warning("push for %s: could not drop %d old phones: %s", p.approval_id, len(gone), type(error).__name__)
            return
    log.info("push for %s: %d phones, %d dropped", p.approval_id, len(p.tokens), len(gone))

