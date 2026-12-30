"""Offline catalog checks. These do not require Nim or rendering libraries."""
import contextlib
import io
import json
import runpy
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
finder = runpy.run_path(str(ROOT / "sculpt"))
# Found through world/CATALOG.md, which a public checkout does not include.
FILM_ONLY = {"Vale's office", "addValesOffice"}


def cli(*args, status=0):
    result = subprocess.run([sys.executable, str(ROOT / "sculpt"), *args],
                            cwd=ROOT / "tests", capture_output=True, text=True)
    if result.returncode != status:
        raise AssertionError(result.stdout + result.stderr)
    return result


class FinderTests(unittest.TestCase):
    def test_render_channels(self):
        prod = json.loads(cli("list", "--channel", "production", "--json").stdout)
        dev = json.loads(cli("list", "--channel", "development", "--json").stdout)
        self.assertEqual({t["topic"] for t in prod}, set(finder["production_api"]()))
        self.assertEqual(len(prod) + len(dev), len(finder["catalog"]()))
        self.assertTrue(all(t["shot_import"] == "import sculpt/production" and
                            t["build_flag"] == "-d:sculptProduction" for t in prod))
        self.assertTrue(all(t["channel"] == "development" for t in dev))
        for symbol in ("nativeDelivery", "refineSubject", "bakeCheeks", "expressiveSpeech", "settledPlan", "dialoguePlan", "Temperament",
                       "ActorProfile", "actorProfile", "feeling", "during", "EmotionCue"):
            with self.subTest(symbol=symbol):
                self.assertEqual(json.loads(cli("show", symbol, "--json", "--channel",
                                                "production", status=1).stdout), [])
                hit = json.loads(cli("show", symbol, "--json").stdout)[0]
                self.assertEqual(hit["shot_import"], "import sculpt/development")
                self.assertEqual(hit["build_flag"], "-d:sculptDevelopment")
        hit = json.loads(cli("find", "final render preset", "--channel", "production",
                             "--limit", "1", "--json").stdout)[0]
        self.assertEqual(hit["topic"], "final-render")
        self.assertNotIn("nativeDelivery", hit["definitions"])

    def test_export_marker_and_multiplication(self):
        export = finder["EXPORT"]
        self.assertIsNone(export.match("  raw*(1'f32/magnitude)"))
        self.assertEqual(export.match("func raw*(x: int): int = x")[1], "raw")
        self.assertEqual(export.match("  Reading*[N] = object")[1], "Reading")

    def test_rank_tasks(self):
        topics = finder["catalog"]()
        for query, expected in [
            ("final render preset", "final-render"),
            ("story pacing", "story-plan"),
            ("scene feels rushed", "story-plan"),
            ("motivated light", "story-plan"),
            ("hold before cutting", "story-plan"),
            ("looks like a video game", "lived-in"),
            ("room bounce light", "lived-in"),
            ("turn off wear for a stylised scene", "realism"),
            ("empty background behind subject", "realism"),
            ("aerial perspective haze", "open-air"),
            ("sky is an empty gradient", "open-air"),
            ("bare ground looks like plastic", "open-country"),
            ("cracked asphalt", "worn-paving"),
            ("modernise an old film", "natural"),
            ("face too dark", "portrait-light"),
            ("light a face", "portrait-light"),
            ("silhouette shot", "portrait-light"),
            ("dead eyes", "idle-life"),
            ("character looks like a mannequin", "idle-life"),
            ("person standing idle", "idle-life"),
            ("statue", "idle-life"),
            ("skin looks like plastic", "default-people"),
            ("eye color looks odd", "default-people"),
            ("everyone looks the same", "default-people"),
            ("buildings look fake", "buildings"),
            ("street of houses", "buildings"),
            ("lit windows at night", "buildings"),
            ("rain streaks on a wall", "buildings"),
            ("make a hand lit scene realistic", "natural"),
            ("ceramic stoneware", "interior"),
            ("mechanical choreography", "drive-bank"),
            ("robot fight choreography", "brawl"),
            ("fight looks bouncy", "ragdoll"),
            ("motion capture import", "mocap"),
            ("retarget a boxer to a robot", "mocap"),
            ("secondary motion plates", "jank"),
            ("crash zoom", "fightcam"),
            ("block animatic of a fight", "fightcam"),
            ("limb teleports for one frame", "fightcam"),
            ("sparks look fake", "sparks"),
            ("sparks from metal scraping the road", "sparks"),
            ("is the fight shot readable", "fightcam"),
            ("heavy body slam", "ragdoll"),
            ("climb on a bigger fighter's back", "ragdoll"),
            ("which punches missed and by how far", "ragdoll"),
            ("tackle with momentum", "ragdoll"),
            ("crumple a car", "wreckage"),
            ("dent metal where it was hit", "wreckage"),
            ("double exposure after a cut", "ramp-score"),
            ("cracked road under a heavy footstep", "road-wreck"),
            ("ground damage crater", "road-wreck"),
            ("vehicle suspension", "suspension"),
            ("slipstream", "pass-wake"),
            ("street outside window", "shopfront"),
            ("shelf props", "shelf-plan"),
            ("background actors", "walk-past"),
            ("virtual location scouting", "scout"),
            ("handheld camera orbit", "camera-rig"),
            ("camera push spoken words", "word-push"),
            ("worn wood", "worn-walnut"),
            ("expressive mouth movement", "diction"),
            ("keep a hand on a screwdriver", "grip"),
            ("pen floats above paper", "contacts"),
            ("rack focus", "focus"),
            ("feet sliding", "walk"),
            ("heel strike", "walk"),
            ("casual sweater", "pullover"),
            ("slouchy gait", "gait"),
            ("pelvis speed", "stride-balance"),
            ("walking in a suit", "walk-suit"),
            ("actor blocking", "planted-action"),
            ("walk around a chair", "blocking"),
            ("pick up a cup on a word", "blocking"),
            ("physical acting", "body-action"),
            ("crouch sidestep lunge", "planted-action"),
            ("sock shoe heel", "lunge-fit"),
            ("sync arm swing", "arm-carriage"),
            ("leg tissue", "leg-tissue"),
            ("seat depth", "hip-fit"),
            ("thigh volume loss", "thigh-section"),
            ("isolate inner quad", "muscle-drive"),
            ("muscle surface beneath trousers", "lower-body"),
            ("standing hip height", "standing-fit"),
            ("waist and hip silhouette", "waist-form"),
            ("body proportions", "body-proportions"),
            ("wrist sleeve cuffs", "cuff-mount"),
            ("trigger camera cut", "triggers"),
            ("how do I trace a pixel", "passes"),
            ("how do I make someone blink", "acting"),
            ("three actors around a table", "ensemble"),
            ("chin dips on a downward glance", "subtext"),
            ("soften speech nods", "speech-motion"),
            ("temperament body movement", "body-acting"),
            ("laugh shoulder bounce", "laughter"),
            ("moving background plate", "backplate"),
            ("eyes track moving object", "pursuit"),
            ("resting eyelid height", "eyelids"),
            ("what is the best way to animate a face", "face"),
            ("make a new face", "casting"),
            ("Vale's office", "outskirts"),
            ("turn on motion blur", "blur"),
            ("repeated outlines on fast motion", "shutter"),
            ("ghosting", "shutter"),
            ("retime rushed action", "speed-ramp"),
            ("sunlight through cloth", "backlight"),
            ("fix noisy render", "denoise"),
            ("cloth wind", "cloth"),
            ("refine cloth in flight", "gather"),
            ("fabric initial velocity", "gather"),
            ("fabric backlighting", "backlight"),
            ("wind bell", "foley"),
            ("mountain terrain erosion", "alpine"),
            ("moving cloud banks", "clouds"),
            ("bird wings", "flight"),
            ("freeze camera drift", "carry-through"),
            ("bank climbing turn", "banked-flight"),
            ("animal fur", "pelt"),
            ("coat in the wind", "pelt"),
            ("goat hair", "pelt"),
            ("breath vapor", "exhale"),
            ("valley haze", "valley"),
            ("woven fabric texture", "weave"),
            ("thread gaps", "weave"),
            ("worn silk creases", "weave"),
            ("cloth self collision", "folds"),
            ("cloth on moving horns", "snag"),
            ("flying scarf", "snag"),
            ("brief cloth impact", "strike"),
            ("flinch on horn contact", "first-strike"),
            ("first solver correction", "strike"),
            ("scarf sliding off display rail", "snag"),
            ("fur poking through fabric", "brush"),
            ("balls of wool", "yarn"),
            ("loose wool", "fleece"),
            ("flowers in a vase", "bouquet"),
            ("replay recorded fabric", "sheet-guide"),
            ("wicker basket", "wicker"),
            ("market stall", "wicker"),
            ("rolling fruit", "rolling"),
            ("coffee slosh", "sliding-loads"),
            ("toppling dominoes", "rigid-replay"),
            ("transform a robot", "powered-hinge"),
            ("servo torque", "powered-hinge"),
            ("rescue truck", "landing-gear"),
            ("folding armor", "fold-bank"),
            ("gear crank", "gear-crank"),
            ("hydraulic hose", "service-hose"),
            ("industrial metal", "industrial-metal"),
            ("machined sleeve", "machined-sleeve"),
            ("modeling objects", "asset-craft"),
            ("chassis sway", "load-transfer"),
            ("nim physics", "rigid-replay"),
            ("brake a moving tray", "sliding-loads"),
            ("gap at sound cue", "gap"),
            ("pick up a ball", "grasp"),
            ("miss a catch", "snatch"),
            ("extend arm moving target", "reach-span"),
            ("pinch a fabric edge", "snatch"),
            ("check an empty hand", "divert"),
            ("thumb curling toward index", "snatch"),
            ("close fingers around an orange", "grasp"),
            ("worn fingernails", "working-hand"),
            ("first touch between frames", "touch-time"),
            ("ground height", "terrain"),
            ("color grading", "grade"),
            ("slow motion blur render", "render-device"),
            ("render shots in parallel", "render-device"),
            ("ghosted doubled frame motion blur", "gpu-delivery"),
            ("metaprogramming block dsl macro", "named-directives"),
            ("relative timeline marks cyclic cues macro", "cue-declarations"),
            ("declarative shot dsl macro", "shot-dsl"),
        ]:
            if query in FILM_ONLY and not finder["FILM_GUIDE"].exists(): continue
            with self.subTest(query=query):
                hits = finder["find"](topics, query, 1)
                self.assertEqual([t.name for t in hits], [expected])

    def test_cli_from_another_directory(self):
        self.assertIn("topics", cli("check").stdout)
        hits = json.loads(cli("find", "audit_contacts", "--json", "--limit", "1").stdout)
        self.assertEqual(len(hits), 1)
        hit = hits[0]
        self.assertEqual(hit["import"], "import sculpt/contacts")
        self.assertGreater(len(hit["definitions"]["auditContacts"]), 1)
        self.assertEqual(hit["verify"], "./sculpt test contacts")
        self.assertIn("auditContacts(", cli("show", "contacts").stdout)

    def test_imports_and_exact_names(self):
        topics = finder["catalog"]()
        for symbol, module in [("enableCache", "sculpt/dynamics"), ("meshLights", "sculpt/studio"),
                               ("addValesOffice", "world/api"), ("take", "sculpt/director"),
                               ("Take", "sculpt/director"), ("ContactResult", "sculpt/contacts")]:
            if symbol in FILM_ONLY and not finder["FILM_GUIDE"].exists(): continue
            hit = finder["lookup"](topics, symbol)[0].describe(symbol)
            self.assertEqual(hit["import"], "import " + module)
            self.assertEqual(list(hit["definitions"]), [symbol])

    def test_topic_opens_calls_even_when_a_type_shares_its_name(self):
        topics = finder["catalog"]()
        for name, topic in topics.items():
            with self.subTest(topic=name):
                self.assertEqual(list(topic.describe(name)["definitions"]), topic.symbols)
        self.assertEqual(topics["stubble"].describe("stubble")["example_symbol"], "bindStubble")
        hit = finder["lookup"](topics, "Stubble")[0].describe("Stubble")
        self.assertEqual(hit["topic"], "stubble")
        self.assertEqual(list(hit["definitions"]), ["Stubble"])

    def test_live_locations(self):
        hits = json.loads(cli("list", "--json").stdout)
        self.assertTrue(hits)
        for hit in hits:
            with self.subTest(topic=hit["topic"]):
                code = (ROOT / hit["source"]).read_text().splitlines()
                for symbol, locations in hit["definitions"].items():
                    for number in locations:
                        declaration = code[number - 1]
                        if declaration.startswith(("material pub ", "craftMaterial pub ")):
                            self.assertEqual(declaration.split(":")[0].split()[1:], ["pub", symbol])
                        else:
                            self.assertIn(symbol + "*", declaration)
                example = (ROOT / hit["example"]).read_text().splitlines()
                line = example[hit["line"] - 1]
                self.assertIn(hit["example_symbol"], line)
                if hit["topic"] == "meter":
                    self.assertIn(".meter(", line)

    def test_fallback_in_production_shots(self):
        hit = json.loads(cli("show", "perturbNormal", "--json").stdout)[0]
        self.assertEqual(hit["example_symbol"], "perturbNormal")
        line = (ROOT / hit["example"]).read_text().splitlines()[hit["line"] - 1]
        self.assertIn("perturbNormal(", line)

    def test_story_frames_are_checked_against_the_plan(self):
        from PIL import Image
        sys.path.insert(0, str(ROOT / "tools"))
        import story_sheet
        beat = lambda name, start, level, warmth: {
            "name": name, "start": start, "seconds": 1.0, "light": {"level": level, "warmth": warmth}}
        plan = {"fps": 24, "beats": [beat("day", 0, 0.7, 0.0), beat("lamp", 1, 0.3, 0.6), beat("unseen", 2, 0.3, 0.6)]}
        with tempfile.TemporaryDirectory() as tmp:
            def frames(day, lamp):
                Image.new("RGB", (32, 18), day).save(Path(tmp) / "frame_0004.png")
                Image.new("RGB", (32, 18), lamp).save(Path(tmp) / "frame_0030.png")
                return story_sheet.compare(plan, tmp)
            _, notes, missing = frames((190, 190, 190), (90, 60, 30))
            self.assertEqual((notes, missing), ([], ["unseen"]))
            _, notes, _ = frames((90, 90, 90), (150, 150, 190))
            self.assertEqual([n["code"] for n in notes], ["LIGHT_MISSED"] * 2)

    def test_story_scaffold_avoids_a_name_its_scene_cannot_import(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.assertIn("beats.nim", cli("new", f"{tmp}/plan.nim", "--template", "story", status=1).stderr)
            cli("new", f"{tmp}/beats.nim", "--template", "story")
            self.assertIn("plan.report", (Path(tmp) / "beats.nim").read_text())

    def test_unknown_and_invalid_commands(self):
        self.assertEqual(json.loads(cli("find", "qzxnovalue", "--json", status=1).stdout), [])
        self.assertIn("No match", cli("show", "rack", status=1).stderr)
        self.assertIn("positive", cli("find", "grip", "--limit", "0", status=2).stderr)
        self.assertIn("Unknown topic", cli("test", "../", status=2).stderr)

    def test_stale_entry_does_not_disable_search(self):
        catalog = finder["catalog"]
        row = next(s for s in finder["GUIDE"].read_text().splitlines() if s.startswith("| [contacts]"))
        # The finder reports project-relative paths and reads both guides.
        # Keep this single-catalog fixture isolated from the live world catalog.
        with tempfile.TemporaryDirectory(dir=ROOT) as tmp:
            guide = Path(tmp) / "SCULPT.md"
            broken = row.replace("[contacts]", "[broken]").replace("`auditContacts`", "`missingSymbol`")
            guide.write_text("\n".join([row, broken, row]))
            with patch.dict(catalog.__globals__, GUIDE=guide, FILM_GUIDE=guide.with_name("CATALOG.md")):
                with self.assertRaisesRegex(ValueError, "missingSymbol"):
                    catalog()
                warnings = io.StringIO()
                with contextlib.redirect_stderr(warnings):
                    self.assertEqual(list(catalog(strict=False)), ["contacts"])
                self.assertIn("duplicate topic", warnings.getvalue())
                self.assertIn("SCULPT.md:2", warnings.getvalue())


if __name__ == "__main__":
    unittest.main()
