"""Sign-in on every route (contract 3, D24, Q1), with the token checks swapped for fakes and real Postgres.

Routes still answer 501 `not_built` after sign-in, so 501 here means "signed in and allowed".
"""
import time

import pytest
from fastapi.testclient import TestClient

from app import db, deps, seed
from app.main import app
from app.models import Membership, User
from app.settings import settings

OWNER_UID = seed.read_seed()["owner"]["user_id"]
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
APP_ROUTES = [("GET", "/me", None), ("POST", "/shops/join", {"code": "K7M2QX"})]
MEMBER_ROUTES = [("POST", "/livekit/token", {"language": "hi"}), ("GET", "/entries/today", None)]
OWNER_ROUTES = [("GET", "/stock", None), ("GET", "/credit", None), ("POST", "/approvals/a-1/decision", {"decision": "approve"})]
SALE = {"items": [{"product_id": "p-parleg", "qty": 1}]}


@pytest.fixture
def api(seeded, db_url, monkeypatch):
    """A client on the seeded test database. Ramu is a helper; the stranger has no shop."""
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
    yield client
    app.dependency_overrides.clear()


def call(api, method, path, body=None, token=None, headers=None):
    h = dict(headers or {})
    if token:
        h["Authorization"] = f"Bearer {token}"
    return api.request(method, path, json=body, headers=h)


@pytest.mark.parametrize("method,path,body", APP_ROUTES + MEMBER_ROUTES + OWNER_ROUTES)
@pytest.mark.parametrize("token", [None, "forged"])
def test_no_or_bad_token_is_unauthenticated(api, method, path, body, token):
    response = call(api, method, path, body, token)
    assert (response.status_code, response.json()) == (401, {"detail": "unauthenticated"})


@pytest.mark.parametrize("method,path,body", APP_ROUTES)
def test_signed_in_without_a_shop_can_reach_me_and_join(api, method, path, body):
    assert call(api, method, path, body, "stranger").status_code == 501


@pytest.mark.parametrize("method,path,body", MEMBER_ROUTES + OWNER_ROUTES)
def test_signed_in_without_a_shop_is_not_a_member(api, method, path, body):
    response = call(api, method, path, body, "stranger")
    assert (response.status_code, response.json()) == (403, {"detail": "not_member"})


@pytest.mark.parametrize("method,path,body", OWNER_ROUTES)
def test_a_helper_cannot_open_owner_screens(api, method, path, body):
    response = call(api, method, path, body, "ramu")
    assert (response.status_code, response.json()) == (403, {"detail": "owner_only"})
    assert call(api, method, path, body, "owner-email").status_code == 501


@pytest.mark.parametrize("method,path,body", MEMBER_ROUTES)
def test_both_roles_reach_member_routes(api, method, path, body):
    assert call(api, method, path, body, "ramu").status_code == 501
    assert call(api, method, path, body, "owner-email").status_code == 501


def test_the_first_call_creates_the_user_named_from_google(api):
    call(api, "GET", "/me", token="stranger")
    with api.db() as session:
        assert session.get(User, "uid-stranger").name == "Stranger Danger"


def test_an_email_account_has_no_name_until_it_gives_one(api):
    call(api, "GET", "/me", token="owner-email")
    with api.db() as session:
        assert session.get(User, OWNER_UID).name is None
    call(api, "GET", "/me", token="owner-google")
    with api.db() as session:
        assert session.get(User, OWNER_UID).name == "Mohan Lal"


def test_a_checked_token_is_not_checked_again_until_it_expires(api):
    for _ in range(3):
        call(api, "GET", "/me", token="ramu")
    assert api.calls["firebase"] == 1


def test_the_role_comes_from_the_membership_not_the_request(api):
    response = call(api, "GET", "/stock", token="ramu", headers={"X-VV-Role": "owner", "X-Shop-Id": "shop-demo"})
    assert response.json() == {"detail": "owner_only"}


# ---- the worker ----------------------------------------------------------------------------------


def test_the_worker_acts_as_the_person_in_the_room(api):
    response = call(api, "POST", "/tools/calculate_total", SALE, "worker", {"X-VV-User": "uid-ramu"})
    assert response.status_code == 501


@pytest.mark.parametrize("token", [None, "forged", "ramu"])
def test_only_the_workers_own_token_reaches_the_tools(api, token):
    response = call(api, "POST", "/tools/calculate_total", SALE, token, {"X-VV-User": "uid-ramu"})
    assert (response.status_code, response.json()) == (401, {"detail": "unauthenticated"})


@pytest.mark.parametrize("user", ["uid-stranger", "uid-nobody"])
def test_the_worker_cannot_act_for_someone_without_a_shop(api, user):
    response = call(api, "POST", "/tools/calculate_total", SALE, "worker", {"X-VV-User": user})
    assert (response.status_code, response.json()) == (403, {"detail": "not_member"})


def test_the_dev_setting_skips_the_worker_token(api, monkeypatch):
    monkeypatch.setattr(settings, "worker_auth_dev", True)
    assert call(api, "POST", "/tools/calculate_total", SALE, None, {"X-VV-User": "uid-ramu"}).status_code == 501
    assert api.calls["worker"] == 0


def test_the_dev_setting_is_refused_on_cloud_run(monkeypatch):
    monkeypatch.setattr(settings, "worker_auth_dev", True)
    monkeypatch.setenv("K_SERVICE", "ledger-api")
    with pytest.raises(RuntimeError):
        deps.check_worker_dev_setting()


def test_without_worker_settings_every_worker_call_is_refused(monkeypatch):
    monkeypatch.setattr(settings, "worker_audience", None)
    with pytest.raises(deps.BadToken):
        deps.verify_worker_token("anything")


def test_the_approval_route_takes_the_owner_or_the_worker(api):
    assert call(api, "GET", "/approvals/a-1", token="owner-email").status_code == 501
    assert call(api, "GET", "/approvals/a-1", token="ramu").json() == {"detail": "owner_only"}
    assert call(api, "GET", "/approvals/a-1", None, "worker", {"X-VV-User": "uid-ramu"}).status_code == 501
    assert call(api, "GET", "/approvals/a-1", None, "ramu", {"X-VV-User": "uid-ramu"}).status_code == 401


def test_display_name_falls_back_to_the_role():
    member = deps.Member(user_id="u", name=None, shop_id="s", role="helper", via="app")
    assert member.display_name == "Helper"
