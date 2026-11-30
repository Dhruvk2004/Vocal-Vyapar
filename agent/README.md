# agent/: agent worker (owner: Niranjan)

Python, LiveKit Agents 1.9 + the Google plugin, on a Compute Engine VM. Joins the LiveKit room as the second
participant, runs the Gemini 3.8 Live session (Agent Platform, service account, no API key), runs Gemini's
tool calls against the Ledger API, and sends contract-1 events to the app on topic `agent-events`.

## Run
```bash
make setup                                   # from the repo root, once
cp ../.env.example ../.env                   # fill in values; never commit .env
cd agent && ../.venv/bin/python -m vv_agent.worker console   # talk from the laptop mic, no app needed
cd agent && ../.venv/bin/python -m vv_agent.worker dev       # join LiveKit Cloud rooms
```

## Test
```bash
make agent-test        # every event the worker builds is checked against contracts/agent-events.schema.json
```

`vv_agent/events.py` is the only place events are built. Send them through `EventEmitter`, never by hand.
