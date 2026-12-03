"""POST /livekit/token (contract 3 steps 1–5): each token is decoded with the same test key and checked.

The key and secret here are made up for the tests; the real ones live only in Secret Manager.
"""
import base64
import json
import re
import time

import pytest
from livekit import api as lk
from pydantic import SecretStr

from app import livekit
from app.settings import settings
from tests.conftest import OWNER_UID

KEY, SECRET = "test-key", "test-secret-made-up-for-the-tests-only"
URL = "wss://vocalvyapar-test.livekit.cloud"


@pytest.fixture
def configured(api, monkeypatch):
    monkeypatch.setattr(settings, "livekit_url", URL)
    monkeypatch.setattr(settings, "livekit_api_key", SecretStr(KEY))
    monkeypatch.setattr(settings, "livekit_api_secret", SecretStr(SECRET))
    livekit.token_requests.clear()
    yield api
    livekit.token_requests.clear()


def ask(api, token="ramu", language="hi"):
    return api.call("POST", "/livekit/token", {"language": language}, token)


def claims_of(response):
    """Checks the signature with the test secret, then returns the grants."""
    return lk.TokenVerifier(KEY, SECRET).verify(response.json()["token"])


def payload_of(response) -> dict:
    part = response.json()["token"].split(".")[1]
    return json.loads(base64.urlsafe_b64decode(part + "=" * (-len(part) % 4)))


def test_the_helper_gets_a_room_of_their_own_with_the_agent_dispatched(configured):
    response = ask(configured, "ramu", "ta")
    assert response.status_code == 200
    body = response.json()
    assert body["url"] == URL
    assert re.fullmatch(r"vv-shop-demo-uid-ramu-[a-z0-9]{6}", body["room"])

    claims = claims_of(response)
    assert claims.identity == "uid-ramu"
    video = claims.video
    assert (video.room_join, video.room) == (True, body["room"])
    assert (video.can_publish, video.can_subscribe, video.can_publish_data) == (True, True, False)
    assert video.can_publish_sources == ["microphone"]
    assert not (video.room_admin or video.room_create or video.room_list)

    [dispatch] = claims.room_config.agents
    assert dispatch.agent_name == "vocal-vyapar-agent"
    assert json.loads(dispatch.metadata) == {
        "user_id": "uid-ramu", "shop_id": "shop-demo", "role": "helper", "language": "ta",
    }


def test_the_owner_is_dispatched_as_the_owner(configured):
    metadata = json.loads(claims_of(ask(configured, "owner-email", "en")).room_config.agents[0].metadata)
    assert metadata == {"user_id": OWNER_UID, "shop_id": "shop-demo", "role": "owner", "language": "en"}


def test_the_agent_name_comes_from_the_setting(configured, monkeypatch):
    monkeypatch.setattr(settings, "livekit_agent_name", "vocal-vyapar-agent-dev")
    assert claims_of(ask(configured)).room_config.agents[0].agent_name == "vocal-vyapar-agent-dev"


def test_every_sitting_gets_a_new_room(configured):
    assert len({ask(configured).json()["room"] for _ in range(5)}) == 5


def test_the_token_lasts_ten_minutes(configured):
    payload = payload_of(ask(configured))
    assert abs(payload["exp"] - (time.time() + 600)) < 5


def test_a_token_signed_with_another_secret_is_not_ours(configured):
    with pytest.raises(Exception):
        lk.TokenVerifier(KEY, "some-other-secret-of-the-same-length!!").verify(ask(configured).json()["token"])


@pytest.mark.parametrize("language", ["mr", "HI", ""])
def test_an_unknown_language_is_refused(configured, language):
    assert ask(configured, language=language).status_code == 422


def test_the_eleventh_token_in_a_minute_is_too_many(configured):
    for _ in range(10):
        assert ask(configured).status_code == 200
    response = ask(configured)
    assert (response.status_code, response.json()) == (429, {"detail": "too_many_tries"})
    assert ask(configured, "owner-email").status_code == 200  # per person


def test_the_limit_frees_up_after_a_minute(monkeypatch):
    clock = [1000.0]
    monkeypatch.setattr(livekit.time, "monotonic", lambda: clock[0])
    limit = livekit.RateLimit(limit=2, window=60)
    assert limit.allow("u") and limit.allow("u") and not limit.allow("u")
    clock[0] += 60
    assert limit.allow("u")


def test_no_shop_no_token(configured):
    response = ask(configured, "stranger")
    assert (response.status_code, response.json()) == (403, {"detail": "not_member"})


def test_without_livekit_keys_the_answer_is_not_configured(configured, monkeypatch):
    monkeypatch.setattr(settings, "livekit_api_secret", None)
    response = ask(configured)
    assert (response.status_code, response.json()) == (503, {"detail": "not_configured"})


def test_the_secret_never_appears_in_the_answer(configured):
    assert SECRET not in ask(configured).text
    assert SECRET not in repr(settings)
