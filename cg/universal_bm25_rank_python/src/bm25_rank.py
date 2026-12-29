"""BM25 relevance ranking with field weights, any-term matching, and "more like this".

Substring search that requires every query word answers "where is this exact
thing"; it cannot answer "what do we already know that is related to this".
A task description like "dashed hairline stroke at Arch D zoom" shares only a
word or two with the note that actually matters, so an all-words filter returns
nothing and the agent concludes there is no prior work. Coverage needs ranking
by *relevance*, where any shared term counts and rare terms count most.

The decisions that matter:

* **Any term matches; rare terms dominate.** Okapi BM25 scores each document by
  summing per-term contributions weighted by inverse document frequency, so a
  note sharing one rare word ("hairline") outranks one sharing three common ones.
* **Fields are weighted before length normalisation** (BM25F-style). A title hit
  is worth more than a body hit, and a long note does not win just by being long.
* **Identifiers survive tokenisation.** ``camelCase``, ``snake_case`` and
  hyphenated ids such as ``P2-05`` produce both the whole token and its parts,
  so ``lb_render_tile`` matches ``render tile`` and ``p2-05`` matches exactly.
* **"More like this" uses the document's own distinctive terms** (top TF-IDF),
  which finds siblings written in different words without a model or network.
* **Deterministic.** Ties break on document id; no randomness, no global state.

What this owns: tokenising, indexing, scoring, related-document queries.
What it does not own: where documents come from, or how results are shown.
"""

from __future__ import annotations

import math
import re
from collections import Counter
from dataclasses import dataclass
from typing import Iterable, Mapping, Sequence

#: Small English stopword list; callers can pass their own.
DEFAULT_STOPWORDS = frozenset(
    """a an and are as at be been but by can could did do does for from had has have
    if in into is it its may might more most must no not of on or our over same should
    so such than that the their then there these they this those through to too under
    up use used using was we were what when where which while who will with would you
    your also any each only other via per new now one two all both""".split()
)

_WORD = re.compile(r"[A-Za-z0-9]+(?:[-_.][A-Za-z0-9]+)*")
_CAMEL = re.compile(r"[A-Z]+(?=[A-Z][a-z])|[A-Z]?[a-z]+|[A-Z]+|\d+")


class RankError(ValueError):
    """A request the index cannot carry out."""


@dataclass(frozen=True)
class Scored:
    """One ranked document."""

    doc_id: str
    score: float
    matched: tuple[str, ...]


def _stem(term: str) -> str:
    """Plural folding only: ``hairlines`` -> ``hairline``, ``boxes`` -> ``box``.

    Deliberately minimal; aggressive stemming merges unrelated identifiers.
    """
    if len(term) > 4 and term.endswith("ies"):
        return term[:-3] + "y"
    if len(term) > 4 and term.endswith(("ses", "xes", "zes", "ches", "shes")):
        return term[:-2]
    if len(term) > 3 and term.endswith("s") and not term.endswith(("ss", "us", "is")):
        return term[:-1]
    return term


def _split_chunk(chunk: str) -> list[str]:
    """camelCase is split; single-case chunks such as ``p2`` stay whole."""
    if chunk.islower() or chunk.isupper() or chunk.isdigit():
        return [chunk]
    return _CAMEL.findall(chunk)


def tokenize(text: str, stopwords: Iterable[str] = DEFAULT_STOPWORDS, min_len: int = 2) -> list[str]:
    """Lower-case terms, keeping compound identifiers whole *and* split.

    ``lb_renderTile`` yields ``lb_rendertile``, ``lb``, ``render``, ``tile``.
    Plurals are folded. Stopwords and terms shorter than ``min_len`` are dropped
    (digits excepted, so ``05`` in ``P2-05`` survives).
    """
    if not isinstance(text, str):
        return []
    stop = stopwords if isinstance(stopwords, (set, frozenset)) else set(stopwords)
    out: list[str] = []
    for m in _WORD.finditer(text):
        whole = m.group(0)
        parts = [p for chunk in re.split(r"[-_.]", whole) if chunk for p in _split_chunk(chunk)]
        low_whole = whole.lower()
        if len(parts) > 1 and low_whole not in stop:
            out.append(low_whole)
        for p in parts:
            lp = p.lower()
            if lp in stop or (len(lp) < min_len and not lp.isdigit()):
                continue
            out.append(_stem(lp))
    return out


class Bm25Index:
    """An in-memory BM25F index over documents made of named text fields."""

    def __init__(
        self,
        field_weights: Mapping[str, float] | None = None,
        k1: float = 1.2,
        b: float = 0.75,
        stopwords: Iterable[str] = DEFAULT_STOPWORDS,
    ) -> None:
        if k1 < 0:
            raise RankError(f"k1 must be >= 0, got {k1}")
        if not 0.0 <= b <= 1.0:
            raise RankError(f"b must be in [0, 1], got {b}")
        weights = dict(field_weights or {"body": 1.0})
        for name, w in weights.items():
            if w <= 0:
                raise RankError(f"field weight for {name!r} must be positive, got {w}")
        self.field_weights = weights
        self.k1 = k1
        self.b = b
        self.stopwords = frozenset(stopwords)
        self._tf: dict[str, Counter] = {}
        self._len: dict[str, float] = {}
        self._df: Counter = Counter()

    def __len__(self) -> int:
        return len(self._tf)

    def __contains__(self, doc_id: object) -> bool:
        return doc_id in self._tf

    def add(self, doc_id: str, fields: Mapping[str, str]) -> None:
        """Index one document. Unknown fields are ignored; re-adding replaces."""
        if not isinstance(doc_id, str) or not doc_id:
            raise RankError("doc_id must be a non-empty string")
        if doc_id in self._tf:
            self.remove(doc_id)
        tf: Counter = Counter()
        for name, weight in self.field_weights.items():
            for term in tokenize(fields.get(name) or "", self.stopwords):
                tf[term] += weight
        self._tf[doc_id] = tf
        self._len[doc_id] = float(sum(tf.values()))
        self._df.update(tf.keys())

    def remove(self, doc_id: str) -> None:
        tf = self._tf.pop(doc_id, None)
        if tf is None:
            return
        self._len.pop(doc_id, None)
        for term in tf:
            self._df[term] -= 1
            if self._df[term] <= 0:
                del self._df[term]

    def idf(self, term: str) -> float:
        """Non-negative BM25 IDF: rare terms high, terms in every doc near zero."""
        n = len(self._tf)
        df = self._df.get(term, 0)
        return math.log(1.0 + (n - df + 0.5) / (df + 0.5)) if n else 0.0

    def _avg_len(self) -> float:
        return (sum(self._len.values()) / len(self._len)) if self._len else 0.0

    def score_terms(self, terms: Sequence[str], doc_id: str, avg_len: float | None = None) -> tuple[float, tuple[str, ...]]:
        tf = self._tf.get(doc_id)
        if not tf:
            return 0.0, ()
        avg = avg_len if avg_len is not None else self._avg_len()
        norm = self.k1 * (1.0 - self.b + self.b * (self._len[doc_id] / avg if avg else 0.0))
        total = 0.0
        matched: list[str] = []
        for term in terms:
            f = tf.get(term, 0.0)
            if f <= 0:
                continue
            total += self.idf(term) * (f * (self.k1 + 1.0)) / (f + norm)
            matched.append(term)
        return total, tuple(matched)

    def search(self, query: str | Sequence[str], limit: int | None = 10,
               ids: Iterable[str] | None = None, min_score: float = 0.0) -> list[Scored]:
        """Rank documents sharing any query term. Empty query -> no results."""
        terms = tokenize(query, self.stopwords) if isinstance(query, str) else [t.lower() for t in query]
        terms = list(dict.fromkeys(terms))
        if not terms:
            return []
        avg = self._avg_len()
        pool = ids if ids is not None else self._candidates(terms)
        hits = []
        for doc_id in pool:
            score, matched = self.score_terms(terms, doc_id, avg)
            if score > min_score:
                hits.append(Scored(doc_id, round(score, 6), matched))
        hits.sort(key=lambda h: (-h.score, h.doc_id))
        return hits[:limit] if limit is not None else hits

    def _candidates(self, terms: Sequence[str]) -> list[str]:
        want = set(terms)
        return [d for d, tf in self._tf.items() if want.intersection(tf)]

    def top_terms(self, doc_id: str, n: int = 12) -> list[str]:
        """The document's most distinctive terms by TF-IDF (ties on term)."""
        tf = self._tf.get(doc_id)
        if tf is None:
            raise RankError(f"unknown doc_id {doc_id!r}")
        ranked = sorted(tf.items(), key=lambda kv: (-(kv[1] * self.idf(kv[0])), kv[0]))
        return [t for t, _ in ranked[:n]]

    def related(self, doc_id: str, limit: int = 10, n_terms: int = 12) -> list[Scored]:
        """Documents most similar to ``doc_id``, excluding itself."""
        terms = self.top_terms(doc_id, n_terms)
        hits = self.search(terms, limit=None)
        return [h for h in hits if h.doc_id != doc_id][:limit]


__all__ = [
    "DEFAULT_STOPWORDS",
    "Bm25Index",
    "RankError",
    "Scored",
    "tokenize",
]
