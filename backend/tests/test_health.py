from fastapi.testclient import TestClient

from app.main import app
from app.routers.tools import TOOL_NAMES

client = TestClient(app)


def test_health():
    assert client.get("/health").json() == {"status": "ok"}


def test_every_tool_route_exists_until_contract_2():
    for name in TOOL_NAMES:
        assert client.post(f"/tools/{name}").status_code == 501
