"""GET /me, PUT /me and POST /shops/join (contract 3, R23), signed in with fake tokens on real Postgres.

Ramu is a helper of the demo shop; the stranger is signed in with no shop (see `api` in conftest.py).
"""
from datetime import datetime, timedelta, timezone

import pytest
from sqlalchemy import func, select

from app.models import JoinAttempt, Membership, User
from app.routers.account import normalize_code
from tests.conftest import OWNER_UID

SHOP = {"shop_id": "shop-demo", "shop_name": "Sharma Kirana Store"}


# ---- GET /me -------------------------------------------------------------------------------------


def test_the_owner_sees_the_shop_code(api):
    response = api.call("GET", "/me", token="owner-email")
    assert response.status_code == 200
    assert response.json() == {"user_id": OWNER_UID, "name": None, "role": "owner", **SHOP, "shop_code": "K7M2QX"}


def test_a_helper_does_not_see_the_shop_code(api):
    assert api.call("GET", "/me", token="ramu").json() == {
        "user_id": "uid-ramu", "name": "Ramu", "role": "helper", **SHOP, "shop_code": None,
    }


def test_a_google_sign_in_comes_back_with_its_name(api):
    assert api.call("GET", "/me", token="owner-google").json()["name"] == "Mohan Lal"


def test_no_shop_yet_is_not_member_and_the_user_row_is_kept(api):
    response = api.call("GET", "/me", token="stranger")
    assert (response.status_code, response.json()) == (404, {"detail": "not_member"})
    with api.db() as session:
        assert session.get(User, "uid-stranger") is not None


# ---- PUT /me -------------------------------------------------------------------------------------


def test_the_name_is_saved_trimmed_and_answered_like_get_me(api):
    response = api.call("PUT", "/me", {"name": "  Mohan  "}, "owner-email")
    assert response.status_code == 200
    assert response.json() == api.call("GET", "/me", token="owner-email").json()
    assert response.json()["name"] == "Mohan"


def test_a_name_can_be_changed(api):
    api.call("PUT", "/me", {"name": "Ramu Kaka"}, "ramu")
    assert api.call("GET", "/me", token="ramu").json()["name"] == "Ramu Kaka"


def test_a_name_in_any_script_is_kept_as_typed(api):
    assert api.call("PUT", "/me", {"name": "रामू"}, "ramu").json()["name"] == "रामू"


@pytest.mark.parametrize("name", ["", "   ", "x" * 41])
def test_a_blank_or_overlong_name_is_refused_and_nothing_changes(api, name):
    assert api.call("PUT", "/me", {"name": name}, "ramu").status_code == 422
    assert api.call("GET", "/me", token="ramu").json()["name"] == "Ramu"


def test_no_shop_yet_cannot_save_a_name(api):
    response = api.call("PUT", "/me", {"name": "Someone"}, "stranger")
    assert (response.status_code, response.json()) == (404, {"detail": "not_member"})
    with api.db() as session:
        assert session.get(User, "uid-stranger").name == "Stranger Danger"


# ---- POST /shops/join ----------------------------------------------------------------------------


@pytest.mark.parametrize("typed", ["K7M2QX", " k7m 2qx ", "k7m2qx"])
def test_the_code_is_read_like_the_app_reads_it(api, typed):
    response = api.call("POST", "/shops/join", {"code": typed}, "stranger")
    assert (response.status_code, response.json()) == (200, {**SHOP, "role": "helper"})


def test_after_joining_get_me_answers_as_a_helper_with_the_google_name(api):
    api.call("POST", "/shops/join", {"code": "K7M2QX"}, "stranger")
    assert api.call("GET", "/me", token="stranger").json() == {
        "user_id": "uid-stranger", "name": "Stranger Danger", "role": "helper", **SHOP, "shop_code": None,
    }
    # And reaches helper routes from now on: nothing of theirs yet today.
    assert api.call("GET", "/entries/today", token="stranger").json() == {"entries": []}


def test_a_wrong_code_is_wrong_code(api):
    response = api.call("POST", "/shops/join", {"code": "AAAAAA"}, "stranger")
    assert (response.status_code, response.json()) == (404, {"detail": "wrong_code"})
    with api.db() as session:
        assert session.get(Membership, "uid-stranger") is None


@pytest.mark.parametrize("token", ["ramu", "owner-email"])
def test_an_account_already_in_a_shop_cannot_join_again(api, token):
    response = api.call("POST", "/shops/join", {"code": "K7M2QX"}, token)
    assert (response.status_code, response.json()) == (409, {"detail": "already_member"})
    with api.db() as session:
        assert session.get(Membership, OWNER_UID).role == "owner"


def test_five_wrong_codes_lock_joining_even_with_the_right_code(api):
    for _ in range(5):
        assert api.call("POST", "/shops/join", {"code": "AAAAAA"}, "stranger").status_code == 404
    response = api.call("POST", "/shops/join", {"code": "K7M2QX"}, "stranger")
    assert (response.status_code, response.json()) == (429, {"detail": "too_many_tries"})
    with api.db() as session:
        assert session.get(Membership, "uid-stranger") is None


def test_wrong_codes_older_than_15_minutes_do_not_count(api):
    api.call("GET", "/me", token="stranger")  # creates the user row
    long_ago = datetime.now(timezone.utc) - timedelta(minutes=16)
    with api.db.begin() as session:
        session.add_all(JoinAttempt(user_id="uid-stranger", ok=False, at=long_ago) for _ in range(5))
    assert api.call("POST", "/shops/join", {"code": "K7M2QX"}, "stranger").status_code == 200


def test_four_wrong_codes_still_let_the_right_one_in(api):
    for _ in range(4):
        api.call("POST", "/shops/join", {"code": "AAAAAA"}, "stranger")
    assert api.call("POST", "/shops/join", {"code": "K7M2QX"}, "stranger").status_code == 200


def test_the_limit_is_per_account(api):
    for _ in range(5):
        api.call("POST", "/shops/join", {"code": "AAAAAA"}, "ramu")  # 409s: not counted, not locked
    with api.db() as session:
        assert session.scalar(select(func.count()).select_from(JoinAttempt)) == 0
    assert api.call("POST", "/shops/join", {"code": "K7M2QX"}, "stranger").status_code == 200


def test_every_try_is_recorded(api):
    api.call("POST", "/shops/join", {"code": "AAAAAA"}, "stranger")
    api.call("POST", "/shops/join", {"code": "K7M2QX"}, "stranger")
    with api.db() as session:
        assert session.scalars(select(JoinAttempt.ok).order_by(JoinAttempt.id)).all() == [False, True]


@pytest.mark.parametrize("typed,code", [(" k7m 2qx ", "K7M2QX"), ("k\t7m2qx\n", "K7M2QX"), ("AB12CD", "AB12CD")])
def test_normalize_code_matches_the_apps_shop_code_normalize(typed, code):
    assert normalize_code(typed) == code
