"""How spoken names are compared: the same rule for the seed's aliases and for lookups."""
import unicodedata


def fold(text: str) -> str:
    """Unicode NFKC, case folded, runs of spaces made one, ends trimmed."""
    return " ".join(unicodedata.normalize("NFKC", text).casefold().split())
