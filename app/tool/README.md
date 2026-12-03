# app/tool: dev LiveKit tools (Role A)

Dev and test only, never shipped in the app. They use the repo's `.venv` (`make setup`) and the
LiveKit keys in the gitignored root `.env`; the phone only ever gets a short-lived room token.

| Tool | What it does |
|---|---|
| `dev_token.py` | Stand-in for `POST /livekit/token` (contract 3) until the Ledger API route exists: same `{url, token, room}` answer and grants (one new room per sitting, microphone only, no data publishing, 10 minutes). `--dispatch` also sends the real worker with the R1 metadata. |
| `replay_publisher.py` | Joins a room as an AGENT-kind participant and plays a contract-1 recording on `agent-events` with its own timing (gaps cut to 8 s). Negative modes: `--kind standard`, `--topic other`, `--repeat-old N`. |
| `livekit_dev.py` | Shared: reads the keys, builds both tokens, names rooms `vv-<shop>-<user>-<6 random>`. |

## Phone against a real room, before the Ledger API exists

```bash
adb reverse tcp:8787 tcp:8787
.venv/bin/python app/tool/dev_token.py --serve 8787 --replay app/assets/replays/sample_sale.jsonl
```

The app's token client points at `http://localhost:8787` (allowed for localhost only); each mic tap
gets a new room and the recording plays into it.

## One room by hand

```bash
.venv/bin/python app/tool/dev_token.py --identity dev-phone --language ta   # prints {url, token, room}
.venv/bin/python app/tool/replay_publisher.py --room <room> --file app/assets/replays/undo.jsonl
```

Don't paste the printed token anywhere; it is valid for 10 minutes.

## Tests

```bash
.venv/bin/python -m pytest -q app/tool/tests                                  # offline
LIVE_LIVEKIT=1 .venv/bin/python -m pytest -q app/tool/tests/test_live_room.py   # real LiveKit Cloud
```
