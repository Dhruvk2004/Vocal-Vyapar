"""Dev stand-in for `POST /livekit/token` (contract 3) until the Ledger API's route exists (owner: Dhruv).

Two ways to use it; both answer `{url, token, room}` exactly like the real route, with the same
grants (join one new room, microphone only, no data publishing, 10 minutes):

    # print one answer
    .venv/bin/python app/tool/dev_token.py --identity dev-phone --language ta

    # serve it on this Mac; the phone reaches it through `adb reverse tcp:8787 tcp:8787`
    .venv/bin/python app/tool/dev_token.py --serve 8787 --replay app/assets/replays/sample_sale.jsonl

With --replay, every new room also gets the replay publisher, so each mic tap in the app plays the
recording through a real room. --dispatch sends the real worker instead (Niranjan's agent).
The keys stay on this Mac (.env); the phone only ever gets the short-lived room token.
"""
from __future__ import annotations

import argparse
import asyncio
import json
import logging
import sys
from pathlib import Path

from aiohttp import web

sys.path.insert(0, str(Path(__file__).resolve().parent))
import livekit_dev  # noqa: E402
import replay_publisher  # noqa: E402

log = logging.getLogger("dev_token")


def answer(keys: livekit_dev.LiveKitKeys, *, identity: str, language: str, dispatch: bool) -> dict[str, str]:
    room = livekit_dev.new_room_name(user_id=identity)
    token = livekit_dev.app_token(keys, room=room, identity=identity, language=language, dispatch=dispatch)
    return livekit_dev.token_answer(keys, room=room, token=token)


def make_app(
    keys: livekit_dev.LiveKitKeys,
    *,
    dispatch: bool = False,
    replay: list[dict] | None = None,
    speed: float = 1.0,
    identity: str = "dev-phone",
) -> web.Application:
    """`POST /livekit/token {language}` as the real route answers it. Like the real one, a call
    without `Authorization: Bearer …` is refused; the token itself is not checked here (dev only)."""
    tasks: set[asyncio.Task] = set()

    async def token(request: web.Request) -> web.Response:
        if not request.headers.get("Authorization", "").startswith("Bearer "):
            return web.json_response({"detail": "unauthenticated"}, status=401)
        try:
            body = await request.json()
        except json.JSONDecodeError:
            return web.json_response({"detail": "bad_request"}, status=400)
        language = body.get("language") if isinstance(body, dict) else None
        if language not in livekit_dev.LANGUAGES:
            return web.json_response({"detail": "bad_language"}, status=422)
        out = answer(keys, identity=identity, language=language, dispatch=dispatch)
        log.info("room %s (%s), token valid until %s", out["room"], language, livekit_dev.expires_at())
        if replay:
            task = asyncio.create_task(replay_publisher.play(out["room"], replay, keys=keys, speed=speed))
            tasks.add(task)
            task.add_done_callback(tasks.discard)
        return web.json_response(out)

    app = web.Application()
    app.router.add_post("/livekit/token", token)
    return app


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--identity", default="dev-phone")
    parser.add_argument("--language", choices=livekit_dev.LANGUAGES, default="hi")
    parser.add_argument("--dispatch", action="store_true", help="dispatch the real worker (vocal-vyapar-agent)")
    parser.add_argument("--serve", type=int, metavar="PORT", help="serve POST /livekit/token on localhost")
    parser.add_argument("--replay", type=Path, metavar="JSONL", help="with --serve: play this into every new room")
    parser.add_argument("--speed", type=float, default=1.0)
    args = parser.parse_args(argv)
    keys = livekit_dev.load_keys()
    if args.serve is None:
        print(json.dumps(answer(keys, identity=args.identity, language=args.language, dispatch=args.dispatch), indent=2))
        return 0
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(message)s", datefmt="%H:%M:%S")
    replay = replay_publisher.load_events(args.replay) if args.replay else None
    app = make_app(keys, dispatch=args.dispatch, replay=replay, speed=args.speed, identity=args.identity)
    # localhost only: the phone reaches it over USB with `adb reverse`, nothing on the network can.
    web.run_app(app, host="127.0.0.1", port=args.serve, print=lambda _: log.info("serving on 127.0.0.1:%d", args.serve))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
