"""Check a recorded agent-events file against contract 1.

Usage: python3 contracts/check_events.py contracts/fixtures/agent-events.sample.jsonl [more.jsonl ...]

Checks every line against agent-events.schema.json, then the ordering rules the schema cannot express:
seq starts at 1 and goes up by 1 per session_id.
Exit code 0 = all good, 1 = problems found (each one printed).
"""
import json
import sys
from pathlib import Path

try:
    from jsonschema import Draft202012Validator
except ImportError:  # pragma: no cover
    sys.exit("jsonschema is missing: run `make setup` (or pip install -r contracts/requirements.txt)")

SCHEMA = json.loads((Path(__file__).parent / "agent-events.schema.json").read_text())
VALIDATOR = Draft202012Validator(SCHEMA)


def check_file(path: Path) -> list[str]:
    problems: list[str] = []
    last_seq: dict[str, int] = {}
    for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
        if not line.strip():
            continue
        try:
            event = json.loads(line)
        except json.JSONDecodeError as e:
            problems.append(f"{path}:{n}: not JSON ({e})")
            continue
        for err in sorted(VALIDATOR.iter_errors(event), key=lambda e: list(e.path)):
            where = "/".join(str(p) for p in err.path) or "(event)"
            problems.append(f"{path}:{n}: {where}: {err.message}")
        sid, seq = event.get("session_id"), event.get("seq")
        if isinstance(sid, str) and isinstance(seq, int):
            expected = last_seq.get(sid, 0) + 1
            if seq != expected:
                problems.append(f"{path}:{n}: seq {seq} for session {sid}, expected {expected}")
            last_seq[sid] = seq
    return problems


def main(argv: list[str]) -> int:
    if not argv:
        print(__doc__)
        return 2
    problems = [p for arg in argv for p in check_file(Path(arg))]
    for p in problems:
        print(p)
    print(f"{'FAIL' if problems else 'OK'}: {len(argv)} file(s), {len(problems)} problem(s)")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
