"""Validation helpers for the worker's Ledger API tool arguments."""


def normalize_product_names(names: object) -> list[str]:
    if not isinstance(names, list) or not 1 <= len(names) <= 10:
        raise ValueError("provide between 1 and 10 product names")

    normalized: list[str] = []
    for name in names:
        if not isinstance(name, str):
            raise ValueError("product names must be non-empty and at most 80 characters")
        name = name.strip()
        if not name or len(name) > 80:
            raise ValueError("product names must be non-empty and at most 80 characters")
        normalized.append(name)

    return normalized
