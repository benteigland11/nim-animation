import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from src.bm25_rank import Bm25Index, RankError, tokenize  # noqa: E402

DOCS = {
    "hairline": {"title": "Dashed hairline stroke fidelity",
                 "body": "Zero-width hairline strokes render one device pixel wide at any zoom. Dash phase resets per subpath."},
    "dxf": {"title": "P2-05 DXF polyline export",
            "body": "Calibrated LWPOLYLINE export in millimetres with layer names from markup subjects."},
    "tiles": {"title": "Zero-copy tile ABI",
              "body": "lb_render_tile writes RGBA into caller buffers; stroke and fill reuse the tile cache."},
    "long": {"title": "General notes",
             "body": " ".join(["render pixel buffer stroke"] * 60)},
}


def build(**kw):
    idx = Bm25Index({"title": 3.0, "body": 1.0}, **kw)
    for k, v in DOCS.items():
        idx.add(k, v)
    return idx


class TokenizeTests(unittest.TestCase):
    def test_identifiers_whole_and_split(self):
        toks = tokenize("lb_renderTile P2-05 the HTTPServer")
        for t in ("lb_rendertile", "render", "tile", "p2-05", "p2", "05", "http", "server"):
            self.assertIn(t, toks)
        self.assertNotIn("the", toks)

    def test_non_string(self):
        self.assertEqual(tokenize(None), [])  # type: ignore[arg-type]

    def test_plural_folding(self):
        self.assertEqual(tokenize("hairlines boxes policies class"), ["hairline", "box", "policy", "class"])


class SearchTests(unittest.TestCase):
    def test_any_term_matches_and_rare_terms_dominate(self):
        idx = build()
        hits = idx.search("hairline at arch d zoom with buffers")
        self.assertEqual(hits[0].doc_id, "hairline")
        self.assertIn("hairline", hits[0].matched)

    def test_title_weight_beats_body(self):
        idx = build()
        self.assertEqual(idx.search("dxf")[0].doc_id, "dxf")
        self.assertEqual(idx.search("p2-05")[0].doc_id, "dxf")

    def test_length_normalisation(self):
        idx = build()
        # "long" repeats stroke 60x but should not swamp a focused title hit
        top = idx.search("hairline stroke")[0]
        self.assertEqual(top.doc_id, "hairline")

    def test_identifier_query(self):
        self.assertEqual(build().search("render tile")[0].doc_id, "tiles")

    def test_empty_and_unknown(self):
        idx = build()
        self.assertEqual(idx.search(""), [])
        self.assertEqual(idx.search("zzzz"), [])

    def test_deterministic_ties(self):
        idx = Bm25Index()
        idx.add("b", {"body": "identical words"})
        idx.add("a", {"body": "identical words"})
        idx.add("c", {"body": "unrelated text"})
        self.assertEqual([h.doc_id for h in idx.search("identical")], ["a", "b"])

    def test_replace_and_remove(self):
        idx = build()
        idx.add("dxf", {"title": "renamed", "body": "nothing about export"})
        self.assertNotIn("dxf", [h.doc_id for h in idx.search("lwpolyline")])
        idx.remove("dxf")
        self.assertNotIn("dxf", idx)
        self.assertEqual(len(idx), 3)
        idx.remove("missing")  # no error

    def test_limit_ids_min_score(self):
        idx = build()
        self.assertEqual(len(idx.search("stroke", limit=1)), 1)
        self.assertEqual([h.doc_id for h in idx.search("stroke", ids=["tiles"])], ["tiles"])
        self.assertEqual(idx.search("stroke", min_score=1e9), [])


class RelatedTests(unittest.TestCase):
    def test_related_excludes_self(self):
        idx = build()
        idx.add("hairline2", {"title": "Hairline dash phase", "body": "dash phase hairline subpath zoom"})
        rel = idx.related("hairline", limit=2)
        self.assertEqual(rel[0].doc_id, "hairline2")
        self.assertNotIn("hairline", [r.doc_id for r in rel])

    def test_unknown_doc(self):
        with self.assertRaises(RankError):
            build().top_terms("nope")


class ValidationTests(unittest.TestCase):
    def test_bad_params(self):
        with self.assertRaises(RankError):
            Bm25Index(k1=-1)
        with self.assertRaises(RankError):
            Bm25Index(b=2)
        with self.assertRaises(RankError):
            Bm25Index({"body": 0})
        with self.assertRaises(RankError):
            Bm25Index().add("", {"body": "x"})


if __name__ == "__main__":
    unittest.main()
