"""Offline checks for the dev LiveKit tools: token grants match contract 3, the replay keeps the
recording's timing and order, and the local token stand-in answers like the real route."""
from __future__ import annotations

import asyncio
import json
import sys
from datetime import timedelta
from pathlib import Path

import jwt
import pytest
from aiohttp.test_utils import TestClient, TestServer

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import dev_token  # noqa: E402
import livekit_dev  # noqa: E402
import replay_publisher  # noqa: E402

KEYS = livekit_dev.LiveKitKeys(url="wss://test.livekit.cloud", key="APItest", secret="s" * 40)


def claims(token: str) -> dict:
    return jwt.decode(token, KEYS.secret, algorithms=["HS256"], options={"verify_aud": False})


def test_room_names_are_new_every_time_and_follow_r3():
    names = {livekit_dev.new_room_name("s1", "u1") for _ in range(50)}
    assert len(names) == 50
    assert all(n.startswith("vv-s1-u1-") and len(n) == len("vv-s1-u1-") + 6 for n in names)


def test_app_token_grants_match_the_real_route():
    c = claims(livekit_dev.app_token(KEYS, room="vv-dev-dev-abc123", identity="dev-phone"))
    video = c["video"]
    assert c["sub"] == "dev-phone"
    assert video["roomJoin"] is True and video["room"] == "vv-dev-dev-abc123"
    assert video["canPublish"] is True and video["canSubscribe"] is True
    assert video["canPublishData"] is False  # R7: the phone never sends data
    assert video["canPublishSources"] == ["microphone"]
    assert c["exp"] - c["nbf"] == int(livekit_dev.TOKEN_TTL.total_seconds())
    assert "roomConfig" not in c


def test_dispatch_adds_the_agent_with_r1_metadata():
    c = claims(livekit_dev.app_token(KEYS, room="r", identity="u1", language="ta", role="helper", shop_id="s1", dispatch=True))
    agents = c["roomConfig"]["agents"]
    assert agents[0]["agentName"] == "vocal-vyapar-agent"
    assert json.loads(agents[0]["metadata"]) == {"user_id": "u1", "shop_id": "s1", "role": "helper", "language": "ta"}


def test_unknown_language_is_refused():
    with pytest.raises(ValueError):
        livekit_dev.app_token(KEYS, room="r", identity="u", language="fr")


def test_agent_token_is_agent_kind_and_data_only():
    c = claims(livekit_dev.agent_token(KEYS, room="r"))
    assert c["kind"] == "agent"
    assert c["video"]["canPublishData"] is True and c["video"]["canPublish"] is False
    assert claims(livekit_dev.agent_token(KEYS, room="r", kind="standard"))["kind"] == "standard"


def test_keys_never_print_the_secret():
    assert KEYS.secret not in repr(KEYS) and KEYS.key not in repr(KEYS)


def test_load_keys_needs_all_three(tmp_path, monkeypatch):
    for name in ("LIVEKIT_URL", "LIVEKIT_API_KEY", "LIVEKIT_API_SECRET"):
        monkeypatch.delenv(name, raising=False)
    env = tmp_path / ".env"
    env.write_text("LIVEKIT_URL=wss://x.livekit.cloud\nLIVEKIT_API_KEY=k\n")
    with pytest.raises(SystemExit, match="LIVEKIT_API_SECRET"):
        livekit_dev.load_keys(env)
    monkeypatch.delenv("LIVEKIT_URL", raising=False)
    monkeypatch.delenv("LIVEKIT_API_KEY", raising=False)
    env.write_text("LIVEKIT_URL=ws://x\nLIVEKIT_API_KEY=k\nLIVEKIT_API_SECRET=s\n")
    with pytest.raises(SystemExit, match="wss"):
        livekit_dev.load_keys(env)


def test_every_recording_loads_in_seq_order():
    files = [replay_publisher.DEFAULT_FILE, *sorted((livekit_dev.REPO_ROOT / "app/assets/replays").glob("*.jsonl"))]
    assert len(files) == 10
    for f in files:
        seqs = [e["seq"] for e in replay_publisher.load_events(f)]
        assert seqs == sorted(seqs), f.name


def test_a_line_without_seq_is_refused(tmp_path):
    f = tmp_path / "bad.jsonl"
    f.write_text('{"type": "turn", "ts": "2026-12-01T10:00:00Z"}\n')
    with pytest.raises(ValueError, match="seq"):
        replay_publisher.load_events(f)


def test_gaps_follow_the_recording_cut_to_8_s_and_scaled():
    events = [
        {"seq": 1, "type": "a", "ts": "2026-12-01T10:00:00.000Z"},
        {"seq": 2, "type": "b", "ts": "2026-12-01T10:00:01.500Z"},
        {"seq": 3, "type": "c", "ts": "2026-12-01T10:02:00.000Z"},  # 2 min approval wait
        {"seq": 4, "type": "d", "ts": "2026-12-01T10:01:59.000Z"},  # clock went back
    ]
    assert replay_publisher.gaps(events) == [0.0, 1.5, 8.0, 0.0]
    assert replay_publisher.gaps(events, speed=2) == [0.0, 0.75, 4.0, 0.0]
    with pytest.raises(ValueError):
        replay_publisher.gaps(events, speed=0)


def test_payload_keeps_scripts_as_utf8():
    event = {"seq": 1, "type": "transcript", "ts": "x", "data": {"text": "அரே गलत తెలుగు"}}
    assert json.loads(replay_publisher.payload(event).decode("utf-8")) == event


def _serve(app):
    async def run(check):
        async with TestClient(TestServer(app)) as client:
            await check(client)

    return run


def test_token_server_answers_like_the_route():
    async def check(client):
        r = await client.post("/livekit/token", json={"language": "te"}, headers={"Authorization": "Bearer firebase-jwt"})
        assert r.status == 200
        body = await r.json()
        assert set(body) == {"url", "token", "room"}
        assert body["url"] == KEYS.url and body["room"].startswith("vv-dev-dev-phone-")
        assert claims(body["token"])["video"]["room"] == body["room"]
        r2 = await client.post("/livekit/token", json={"language": "te"}, headers={"Authorization": "Bearer x"})
        assert (await r2.json())["room"] != body["room"]  # a new room per sitting

    asyncio.run(_serve(dev_token.make_app(KEYS))(check))


def test_token_server_refuses_like_the_route():
    async def check(client):
        r = await client.post("/livekit/token", json={"language": "hi"})
        assert r.status == 401 and (await r.json()) == {"detail": "unauthenticated"}
        r = await client.post("/livekit/token", json={"language": "fr"}, headers={"Authorization": "Bearer x"})
        assert r.status == 422
        r = await client.post("/livekit/token", data="nope", headers={"Authorization": "Bearer x"})
        assert r.status == 400

    asyncio.run(_serve(dev_token.make_app(KEYS))(check))


def test_token_ttl_is_ten_minutes():
    assert livekit_dev.TOKEN_TTL == timedelta(minutes=10)
