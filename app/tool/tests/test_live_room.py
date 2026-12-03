"""Live check against the project's LiveKit Cloud (needs .env and the network), so it runs only with
LIVE_LIVEKIT=1:

    LIVE_LIVEKIT=1 .venv/bin/python -m pytest -q app/tool/tests/test_live_room.py

A stand-in "phone" joins a new room with the app's token; the replay publisher plays the sample
recording into it. Every event must arrive in order, from an AGENT-kind participant, on
`agent-events`, and the phone's token must not allow sending data (R7)."""
from __future__ import annotations

import asyncio
import json
import os
import sys
from pathlib import Path

import pytest
from livekit import rtc

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import livekit_dev  # noqa: E402
import replay_publisher  # noqa: E402

pytestmark = pytest.mark.skipif(os.environ.get("LIVE_LIVEKIT") != "1", reason="set LIVE_LIVEKIT=1 to use LiveKit Cloud")


async def _listen_while_playing(*, kind: str, topic: str = livekit_dev.EVENTS_TOPIC, repeat_old: int = 0):
    keys = livekit_dev.load_keys()
    room_name = livekit_dev.new_room_name("test", "phone")
    phone = rtc.Room()
    got: list[tuple[int, str, rtc.ParticipantKind.ValueType]] = []
    phone.on(
        "data_received",
        lambda p: got.append((json.loads(p.data)["seq"], p.topic, p.participant.kind if p.participant else -1)),
    )
    await phone.connect(keys.url, livekit_dev.app_token(keys, room=room_name, identity="test-phone"))
    try:
        events = replay_publisher.load_events(replay_publisher.DEFAULT_FILE)
        sent = await replay_publisher.play(
            room_name, events, keys=keys, speed=50, kind=kind, topic=topic, repeat_old=repeat_old, wait=20, linger=2
        )
        permissions = phone.local_participant.permissions
    finally:
        await phone.disconnect()
    return events, sent, got, permissions


def test_events_arrive_in_order_from_an_agent():
    events, sent, got, permissions = asyncio.run(_listen_while_playing(kind="agent"))
    assert sent == len(events)
    assert [seq for seq, _, _ in got] == [e["seq"] for e in events]
    assert {topic for _, topic, _ in got} == {"agent-events"}
    assert {kind for _, _, kind in got} == {rtc.ParticipantKind.PARTICIPANT_KIND_AGENT}
    assert permissions.can_publish_data is False


def test_negative_modes_are_visible_to_the_app():
    _, _, got, _ = asyncio.run(_listen_while_playing(kind="standard", topic="other", repeat_old=3))
    kinds = {kind for _, _, kind in got}
    assert kinds == {rtc.ParticipantKind.PARTICIPANT_KIND_STANDARD}
    assert {topic for _, topic, _ in got} == {"other"}
    seqs = [seq for seq, _, _ in got]
    assert seqs[-3:] == seqs[:3]  # old seq numbers repeated at the end
