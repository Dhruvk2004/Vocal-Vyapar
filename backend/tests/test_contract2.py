"""Contract 2 is /openapi.json. These tests pin its shape until each route's logic lands."""
import pytest
from fastapi.testclient import TestClient

from app import deps
from app.main import app
from app.models import User
from app.routers.tools import TOOL_NAMES

client = TestClient(app)
OWNER = deps.Member(user_id="uid-test", name="Test", shop_id="shop-demo", role="owner", via="app")


@pytest.fixture(autouse=True)
def signed_in_owner():
    """These tests are about the contract's shape; sign-in is tested in test_auth.py."""
    app.dependency_overrides.update({
        deps.current_user: lambda: User(id="uid-test", name="Test"),
        deps.current_member: lambda: OWNER,
        deps.current_owner: lambda: OWNER,
        deps.worker_member: lambda: OWNER,
        deps.approval_reader: lambda: OWNER,
    })
    yield
    app.dependency_overrides.clear()
SPEC = app.openapi()
SCHEMAS = SPEC["components"]["schemas"]
WORKER = {"X-VV-User": "uid-test"}
# What the server sends (always 2 places), and a spoken amount coming in (0–2 places, made 2 places at once).
MONEY_PATTERNS = {r"^-?\d+\.\d{2}$", r"^[0-9]+(\.[0-9]{1,2})?$"}

ROUTES = {
    ("GET", "/me"),
    ("PUT", "/me"),
    ("POST", "/shops"),
    ("POST", "/shops/join"),
    ("POST", "/livekit/token"),
    ("POST", "/devices"),
    ("GET", "/entries/today"),
    ("GET", "/summary/today"),
    ("GET", "/credit"),
    ("GET", "/stock"),
    ("GET", "/entries/{entry_id}/bill"),
    ("GET", "/customers/{customer_id}/ledger"),
    ("GET", "/approvals/{approval_id}"),
    ("POST", "/approvals/{approval_id}/decision"),
    *{("POST", f"/tools/{name}") for name in TOOL_NAMES},
}

# Routes whose logic has landed; their behaviour is tested in their own files (test_account.py, test_create_shop.py, test_livekit.py, test_lookups.py, test_total_add_customer.py, test_check_rules.py, test_commit.py).
BUILT = {
    ("GET", "/me"), ("PUT", "/me"), ("POST", "/shops"), ("POST", "/shops/join"), ("POST", "/livekit/token"),
    ("POST", "/tools/lookup_customer"), ("POST", "/tools/lookup_product"),
    ("POST", "/tools/calculate_total"), ("POST", "/tools/add_customer"), ("POST", "/tools/check_rules"),
    ("POST", "/tools/commit"), ("POST", "/tools/record_payment"), ("POST", "/tools/restock"),
    ("POST", "/tools/undo_last"), ("POST", "/tools/show_bill"),
    ("POST", "/devices"), ("GET", "/approvals/{approval_id}"), ("POST", "/approvals/{approval_id}/decision"),
    ("GET", "/entries/today"), ("GET", "/summary/today"), ("GET", "/credit"), ("GET", "/stock"),
    ("GET", "/entries/{entry_id}/bill"), ("GET", "/customers/{customer_id}/ledger"),
}

# Every field that carries money, by name. A new money field must be added here.
MONEY_FIELDS = {
    "due", "credit_limit", "unit_price", "line_total", "total", "due_after", "over_by",
    "customer_balance", "amount", "sales_today", "total_due", "cash_in_drawer", "credit_given",
    "credit_repaid", "limit", "received_today", "previous_due", "this_credit", "new_due", "running_due",
}


def _operations(skip=frozenset()):
    for path, item in SPEC["paths"].items():
        for method, op in item.items():
            if (method.upper(), path) in ROUTES - skip:
                yield method.upper(), path, op


def _example_body(op) -> dict | None:
    body = op.get("requestBody")
    if body is None:
        return None
    ref = body["content"]["application/json"]["schema"]["$ref"].rsplit("/", 1)[-1]
    return SCHEMAS[ref]["examples"][0]


def _walk(node, path=""):
    if isinstance(node, dict):
        yield path, node
        for key, value in node.items():
            yield from _walk(value, f"{path}/{key}")
    elif isinstance(node, list):
        for i, value in enumerate(node):
            yield from _walk(value, f"{path}/{i}")


def test_every_route_is_in_the_spec():
    published = {(m.upper(), p) for p, item in SPEC["paths"].items() for m in item}
    assert ROUTES <= published
    assert len(TOOL_NAMES) == 10 and "add_customer" in TOOL_NAMES


@pytest.mark.parametrize("method,path,op", list(_operations(BUILT)), ids=lambda v: v if isinstance(v, str) else "")
def test_every_unbuilt_route_answers_not_built_with_its_example(method, path, op):
    url = path.replace("{entry_id}", "t-1").replace("{customer_id}", "c-meena").replace("{approval_id}", "a-1")
    response = client.request(method, url, json=_example_body(op), headers=WORKER)
    assert response.status_code == 501, response.text
    assert response.json() == {"detail": "not_built"}


@pytest.mark.parametrize("method,path,op", list(_operations()), ids=lambda v: v if isinstance(v, str) else "")
def test_every_route_documents_its_errors_and_sign_in(method, path, op):
    assert ("501" in op["responses"]) == ((method, path) not in BUILT), "only routes not built yet list 501"
    assert "401" in op["responses"]
    assert op.get("security"), f"{method} {path} shows no sign-in"


def test_no_money_is_a_number():
    for where, node in _walk(SCHEMAS):
        assert node.get("type") not in ("number", ["number"]), f"float at {where}"


def test_every_money_field_is_a_two_place_string():
    seen = set()
    for name, schema in SCHEMAS.items():
        for field, prop in schema.get("properties", {}).items():
            if field not in MONEY_FIELDS:
                continue
            seen.add(field)
            options = prop.get("anyOf", [prop])
            strings = [o for o in options if o.get("type") == "string"]
            assert strings, f"{name}.{field} is not a string"
            assert all(o.get("pattern") in MONEY_PATTERNS for o in strings), f"{name}.{field} has no money pattern"
    assert seen == MONEY_FIELDS, f"listed but never used: {MONEY_FIELDS - seen}"


def test_every_qty_is_a_whole_number_of_at_least_one():
    for name, schema in SCHEMAS.items():
        qty = schema.get("properties", {}).get("qty")
        if qty:
            assert qty == {"type": "integer", "minimum": 1, "title": "Qty", "description": qty["description"]}, name


@pytest.mark.parametrize(
    "items",
    [
        [{"product_id": "p-parleg", "qty": 2, "unit_price": 10.5}],  # a float price
        [{"product_id": "p-parleg", "qty": 2, "unit_price": "10.005"}],  # more than 2 places
        [{"product_id": "p-parleg", "qty": 2, "unit_price": "-10.00"}],  # negative spoken price
        [{"product_id": "p-parleg", "qty": 0}],
        [{"product_id": "p-parleg", "qty": 1.5}],  # loose weights are a contract change (gap 2)
        [{"product_id": "p-parleg", "qty": 2, "colour": "red"}],  # unknown field
        [],
    ],
)
def test_bad_items_are_refused_before_any_logic(items):
    response = client.post("/tools/calculate_total", json={"items": items}, headers=WORKER)
    assert response.status_code == 422


def test_tools_need_the_person_in_the_room():
    app.dependency_overrides.clear()
    response = client.post("/tools/lookup_customer", json={"name": "Meena didi"})
    assert response.status_code == 422


def test_commit_answers_saved_or_pending_by_status():
    schema = SPEC["paths"]["/tools/commit"]["post"]["responses"]["200"]["content"]["application/json"]["schema"]
    assert schema["discriminator"]["propertyName"] == "status"
    assert set(schema["discriminator"]["mapping"]) == {"saved", "pending"}


def test_me_carries_the_persons_name():
    me = SCHEMAS["Me"]
    assert "name" in me["required"]
    assert {"type": "null"} in me["properties"]["name"]["anyOf"]


@pytest.mark.parametrize("name", ["", "   ", "x" * 41])
def test_a_blank_or_overlong_name_is_refused(name):
    assert client.put("/me", json={"name": name}).status_code == 422


def test_an_approved_approval_carries_what_the_saved_event_needs():
    saved = SCHEMAS["SavedResult"]["properties"]
    assert {"txn_id", "total", "payment", "customer_balance", "warnings"} <= set(saved)
    assert "saved" in SCHEMAS["ApprovalDetail"]["properties"]
