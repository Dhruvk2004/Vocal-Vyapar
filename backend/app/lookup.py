"""Finding a customer or product from a spoken name, in any of the seed's scripts (J1, J3).

1. Both sides are folded the same way (`app.text.fold`), with punctuation turned into spaces, so "Parle-G",
   "parle g" and "PARLE G" are one name. Vowel signs in Devanagari, Tamil and Telugu are kept: rapidfuzz's
   own clean-up would strip them as punctuation.
2. An exact alias wins alone and is confident.
3. Otherwise every alias is scored (`score`: slips, and extra words like "ko" or "do"), each customer or
   product keeps its best alias, and up to 3 at SHOW or above come back, best first.
   `confident` is true only for a best score of SURE or more that is GAP clear of the next one: the agent
   then goes ahead; otherwise it asks between them instead of guessing.
4. Two customers can share a word ("Meena didi", "Meena kumari"). When the best match rests on a word that
   another one's alias also has, both are offered and neither is confident, whatever the scores.
"""
import unicodedata
from collections.abc import Iterable
from dataclasses import dataclass

from rapidfuzz import fuzz

from app.text import fold

SHOW = 70
SURE = 85
GAP = 10
MAX_MATCHES = 3


def spoken_key(text: str) -> str:
    """fold(), with punctuation (Unicode category P*) and symbols turned into spaces."""
    cleaned = "".join(" " if unicodedata.category(ch)[0] in "PS" else ch for ch in text)
    return fold(cleaned)


# Words that say how someone is addressed, not who: they never make two names alike. Folded, as spoken_key
# leaves them. Latin, Hindi, Tamil, Telugu. Words under 3 letters (ji, ko, do) are ignored anyway.
POLITE = frozenset(
    """
    garu didi bhai bhaiya bhaiyya anna amma akka sahab saab uncle aunty chacha chachi wala wali sir madam
    दीदी भाई भैया अन्ना अम्मा साहब वाला वाली अंकल आंटी
    அக்கா அண்ணா அம்மா பாய் ஜி கிட்ட
    గారు అక్క అన్న అమ్మ భాయ్
    """.split()
)


def _words(text: str) -> set[str]:
    """The words that can name someone: 3 letters or more, not a polite form."""
    return {word for word in text.split() if len(word) >= 3 and word not in POLITE}


def score(query: str, alias: str) -> float:
    """0–100. Spelling slips and word order count fully. Extra spoken words count only when the two share a
    word of 3 letters or more: a lone "g" or "1 kg" shared with another product must not tie it in."""
    best = max(fuzz.ratio(query, alias), fuzz.token_sort_ratio(query, alias))
    if _words(query) & _words(alias):
        best = max(best, 0.95 * fuzz.token_set_ratio(query, alias))
    return best


@dataclass(frozen=True)
class Hit:
    id: str
    score: float
    confident: bool


def best_matches(spoken: str, aliases: Iterable[tuple[str, str]]) -> list[Hit]:
    """`aliases` is (id, alias) pairs, several per id. Returns at most 3 hits, best first."""
    query = spoken_key(spoken)
    if not query:
        return []
    best: dict[str, float] = {}
    shared: dict[str, set[str]] = {}
    query_words = _words(query)
    for item_id, alias in aliases:
        key = spoken_key(alias)
        if key == query:
            return [Hit(item_id, 100.0, True)]
        points = score(query, key)
        if points > best.get(item_id, -1):
            best[item_id] = points
        shared.setdefault(item_id, set()).update(query_words & _words(key))
    ranked = sorted(
        ((item_id, points) for item_id, points in best.items() if points >= SHOW),
        key=lambda pair: (-pair[1], pair[0]),
    )
    if not ranked:
        return []
    top_id, top = ranked[0]
    rivals = {i for i, words in shared.items() if i != top_id and words & shared[top_id]}
    if rivals:
        # Same spoken word in two names: offer the rivals even when their score is low.
        ranked += [(i, best[i]) for i in sorted(rivals, key=lambda i: -best[i]) if best[i] < SHOW]
    ranked = ranked[:MAX_MATCHES]
    runner_up = ranked[1][1] if len(ranked) > 1 else 0.0
    sure = top >= SURE and top - runner_up >= GAP and not rivals
    return [Hit(item_id, points, sure and i == 0) for i, (item_id, points) in enumerate(ranked)]
