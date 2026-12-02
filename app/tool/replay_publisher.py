"""Plays a recorded contract-1 event file into a real LiveKit room, as the agent would (owner: Dhruv).

Dev and test tool only. It joins as an AGENT-kind participant and publishes each JSONL line on the
`agent-events` topic, reliable, with the recording's own gaps (cut to 8 s, like the app's replay).
The app must reach the same screens as in replay mode (P2 integration test).

    .venv/bin/python app/tool/replay_publisher.py --room vv-dev-dev-ab12cd
    .venv/bin/python app/tool/replay_publisher.py --room ROOM --file app/assets/replays/undo.jsonl --speed 2

Negative checks for the app (it must ignore these): --kind standard, --topic other, --repeat-old 5.
"""
from __future__ import annotations

import argparse
import asyncio
import json
import logging
import sys
from datetime import datetime, timedelta
from pathlib import Path

from livekit import rtc

sys.path.insert(0, str(Path(__file__).resolve().parent))
import livekit_dev  # noqa: E402

DEFAULT_FILE = livekit_dev.REPO_ROOT / "contracts" / "fixtures" / "agent-events.sample.jsonl"
MAX_GAP = timedelta(seconds=8)
log = logging.getLogger("replay")


def load_events(path: Path) -> list[dict]:
    """The recording's events in file order. Each must have `seq` and `ts` (contract 1)."""
    events = []
    for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip():
            continue
        event = json.loads(line)
        if "seq" not in event or "ts" not in event or "type" not in event:
            raise ValueError(f"{path.name}:{n}: an event needs type, seq and ts")
        events.append(event)
    if not events:
        raise ValueError(f"{path.name}: no events")
    return events


def _ts(event: dict) -> datetime:
    return datetime.fromisoformat(event["ts"].replace("Z", "+00:00"))


def gaps(events: list[dict], speed: float = 1.0, max_gap: timedelta = MAX_GAP) -> list[float]:
    """Seconds to wait before each event: the recorded gap, never negative, cut to max_gap, / speed."""
    if speed <= 0:
        raise ValueError("speed must be > 0")
    out = [0.0]
    for prev, cur in zip(events, events[1:]):
        gap = max(_ts(cur) - _ts(prev), timedelta(0))
        out.append(min(gap, max_gap).total_seconds() / speed)
    return out


def payload(event: dict) -> bytes:
    return json.dumps(event, ensure_ascii=False, separators=(",", ":")).encode("utf-8")


async def wait_for_listener(room: rtc.Room, timeout: float) -> str | None:
    """Waits until someone other than an agent is in the room (the app). Returns their identity."""
    def listener() -> str | None:
        for p in room.remote_participants.values():
            if p.kind != rtc.ParticipantKind.PARTICIPANT_KIND_AGENT:
                return p.identity
        return None

    found = asyncio.Event()
    room.on("participant_connected", lambda _p: found.set() if listener() else None)
    if listener() is None:
        try:
            await asyncio.wait_for(found.wait(), timeout)
        except asyncio.TimeoutError:
            return None
    return listener()


async def play(
    room_name: str,
    events: list[dict],
    *,
    keys: livekit_dev.LiveKitKeys,
    speed: float = 1.0,
    kind: str = "agent",
    topic: str = livekit_dev.EVENTS_TOPIC,
    repeat_old: int = 0,
    wait: float = 120.0,
    linger: float = 5.0,
) -> int:
    """Joins [room_name], waits for the app, publishes every event. Returns how many were sent."""
    room = rtc.Room()
    token = livekit_dev.agent_token(keys, room=room_name, kind=kind)
    await room.connect(keys.url, token)
    sent = 0
    try:
        who = await wait_for_listener(room, wait)
        if who is None:
            log.warning("no app joined %s within %.0f s; nothing sent", room_name, wait)
            return 0
        log.info("app %s is in %s; playing %d events as kind=%s on %r", who, room_name, len(events), kind, topic)
        for gap, event in zip(gaps(events, speed), events):
            if gap:
                await asyncio.sleep(gap)
            await room.local_participant.publish_data(payload(event), reliable=True, topic=topic)
            sent += 1
            log.info("seq %s %s", event["seq"], event["type"])
        # Old seq numbers after the end: the app must drop them (contract 1 ordering).
        for event in events[:repeat_old]:
            await room.local_participant.publish_data(payload(event), reliable=True, topic=topic)
            sent += 1
            log.info("old seq %s %s (should be ignored)", event["seq"], event["type"])
        await asyncio.sleep(linger)
    finally:
        await room.disconnect()
    return sent


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--room", required=True, help="room the app joined (from dev_token.py)")
    parser.add_argument("--file", type=Path, default=DEFAULT_FILE, help="contract-1 JSONL recording")
    parser.add_argument("--speed", type=float, default=1.0)
    parser.add_argument("--kind", choices=("agent", "standard"), default="agent")
    parser.add_argument("--topic", default=livekit_dev.EVENTS_TOPIC)
    parser.add_argument("--repeat-old", type=int, default=0, metavar="N", help="resend the first N events at the end")
    parser.add_argument("--wait", type=float, default=120.0, help="seconds to wait for the app to join")
    args = parser.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(message)s", datefmt="%H:%M:%S")
    sent = asyncio.run(
        play(
            args.room,
            load_events(args.file),
            keys=livekit_dev.load_keys(),
            speed=args.speed,
            kind=args.kind,
            topic=args.topic,
            repeat_old=args.repeat_old,
            wait=args.wait,
        )
    )
    return 0 if sent else 1


if __name__ == "__main__":
    raise SystemExit(main())
