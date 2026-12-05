"""Fill the bill-card draft from Ledger API tool results (no maths, copy only).

Gemini is asked to keep the draft current with ``update_draft``, but in live calls it often waits until the
read-back, so the app's bill card stayed empty while the shopkeeper talked. These helpers turn each tool result
into draft changes the worker publishes at once. Every value is copied from the Ledger API answer; nothing here
adds, multiplies or rounds money. Each helper returns ``None`` when the result says nothing certain.
"""
from __future__ import annotations

from copy import deepcopy
from typing import Any


def customer_from_lookup(result: dict[str, Any]) -> dict[str, Any] | None:
    """The customer when ``lookup_customer`` found exactly one confident match."""
    matches = result.get("matches")
    if not isinstance(matches, list) or len(matches) != 1:
        return None
    match = matches[0]
    if not isinstance(match, dict) or match.get("confident") is not True:
        return None
    if not isinstance(match.get("id"), str) or not isinstance(match.get("name"), str):
        return None
    customer: dict[str, Any] = {"id": match["id"], "name": match["name"]}
    for field in ("due", "credit_limit"):
        if isinstance(match.get(field), str):
            customer[field] = match[field]
    return customer


def customer_from_add(result: dict[str, Any]) -> dict[str, Any] | None:
    """The customer ``add_customer`` returned, including ``is_new``."""
    if not isinstance(result.get("id"), str) or not isinstance(result.get("name"), str):
        return None
    customer: dict[str, Any] = {"id": result["id"], "name": result["name"]}
    for field in ("due", "credit_limit"):
        if isinstance(result.get(field), str):
            customer[field] = result[field]
    if isinstance(result.get("is_new"), bool):
        customer["is_new"] = result["is_new"]
    return customer


def items_after_product_lookup(
    current: list[dict[str, Any]], result: dict[str, Any]
) -> list[dict[str, Any]] | None:
    """Add each product found with one confident match, quantity not known yet.

    Products already on the bill keep their line as it is. The list price is shown; the line total stays empty
    until ``calculate_total`` prices the sale.
    """
    results = result.get("results")
    if not isinstance(results, list):
        return None
    items = deepcopy(current)
    known = {item.get("product_id") for item in items if isinstance(item, dict)}
    added = False
    for entry in results:
        matches = entry.get("matches") if isinstance(entry, dict) else None
        if not isinstance(matches, list) or len(matches) != 1:
            continue
        match = matches[0]
        if not isinstance(match, dict) or match.get("confident") is not True:
            continue
        product_id, name = match.get("product_id"), match.get("name")
        if not isinstance(product_id, str) or not isinstance(name, str) or product_id in known:
            continue
        unit_price = match.get("unit_price")
        items.append(
            {
                "product_id": product_id,
                "name": name,
                "qty": None,
                "unit_price": unit_price if isinstance(unit_price, str) else None,
                "line_total": None,
            }
        )
        known.add(product_id)
        added = True
    return items if added else None


def priced_sale(result: dict[str, Any]) -> dict[str, Any] | None:
    """Items and total exactly as ``calculate_total`` priced them."""
    items, total = result.get("items"), result.get("total")
    if not isinstance(items, list) or not isinstance(total, str):
        return None
    priced: list[dict[str, Any]] = []
    for item in items:
        if not isinstance(item, dict):
            return None
        priced.append(
            {
                "product_id": item.get("product_id"),
                "name": item.get("name"),
                "qty": item.get("qty"),
                "unit_price": item.get("unit_price"),
                "line_total": item.get("line_total"),
            }
        )
    return {"items": priced, "total": total}
