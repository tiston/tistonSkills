"""Tests de progress.py. Usage : python3 test-progress.py (code 0 si tout passe)."""
import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import progress  # noqa: E402


class Parsing(unittest.TestCase):
    def test_statuts_keep_last_per_step(self):
        text = "STATUT 01 : bloquée, x\nSTATUT 01 : finie\nSTATUT qa-02 : finie\n"
        self.assertEqual(progress.parse_statuts(text), {"01": "finie", "qa-02": "finie"})

    def test_step_states(self):
        got = progress.step_states(
            ["00", "01", "02", "03", "04"],
            {"00": "finie", "01": "bloquée, raison"},
            {"00", "01", "02", "03"},
        )
        self.assertEqual(
            got, {"00": "done", "01": "blocked", "02": "running", "03": "todo", "04": "todo"}
        )

    def test_outcomes(self):
        out = "PASSED tests/a.py::t1\nFAILED tests/a.py::t2 - Err\nnoise\n"
        self.assertEqual(
            progress.parse_outcomes(out),
            [("tests/a.py::t1", "PASSED"), ("tests/a.py::t2", "FAILED")],
        )

    def test_criteria_by_file_stem_and_groups(self):
        criteria = {"C1": {"label": "a", "tests": ["test_a"]}, "C2": {"label": "b", "tests": ["test_b", "test_c"]}}
        outcomes = [("t/test_a.py::x", "PASSED"), ("t/test_a.py::y", "FAILED"), ("t/test_c.py::z", "PASSED")]
        got = progress.criteria_results(criteria, outcomes)
        self.assertEqual(got["C1"], {"passed": 1, "total": 2})
        self.assertEqual(got["C2"], {"passed": 1, "total": 1})

    def test_percent(self):
        self.assertEqual((progress.percent(3, 4), progress.percent(0, 0)), (75, 0))


class Now(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.team = Path(self.tmp.name)
        (self.team / "steps").mkdir()

    def tearDown(self):
        self.tmp.cleanup()

    def test_step_info_parses_title_and_goal(self):
        (self.team / "steps" / "02.md").write_text(
            "# Étape 02 (code-local) : lecture HTTP (Green de C4)\n\nRôle : x.\nBut : faire passer le vert.\n"
        )
        info = progress.step_info(self.team, "02")
        self.assertEqual(info["agent"], "code-local")
        self.assertEqual(info["title"], "lecture HTTP (Green de C4)")
        self.assertEqual(info["goal"], "faire passer le vert.")

    def test_step_info_fallbacks(self):
        (self.team / "steps" / "x.md").write_text("# Titre libre\n")
        info = progress.step_info(self.team, "x")
        self.assertEqual((info["agent"], info["title"], info["goal"]), ("", "Titre libre", ""))
        self.assertEqual(progress.step_info(self.team, "absent")["title"], "absent")

    def test_goal_is_truncated(self):
        (self.team / "steps" / "y.md").write_text("# E (a) : t\nBut : " + "z" * 400 + "\n")
        self.assertLessEqual(len(progress.step_info(self.team, "y")["goal"]), 240)

    def test_agent_model_from_team_md(self):
        (self.team / "team.md").write_text("- code-local : opencode, Qwen4\n- lead : claude opus\n")
        self.assertEqual(progress.agent_model(self.team, "code-local"), "opencode, Qwen4")
        self.assertEqual(progress.agent_model(self.team, "inconnu"), "")
        (self.team / "team.md").write_text("- qa : opencode, Qwen4 (un script à la fois)\n")
        self.assertEqual(progress.agent_model(self.team, "qa"), "opencode, Qwen4")

    def test_recent_signals(self):
        (self.team / "signals.md").write_text("a\n\nb\nc\nd\n")
        self.assertEqual(progress.recent_signals(self.team, 2), ["c", "d"])
        self.assertEqual(progress.recent_signals(self.team / "nope", 2), [])


class Context(unittest.TestCase):
    PHASES = {"Red": ["qa-02"], "Green (code)": ["01", "02", "03"]}
    CRITERIA = {"C6+C7": {"label": "check_contract", "tests": []}, "C8": {"label": "form", "tests": []}}

    def test_where_gives_phase_and_position(self):
        self.assertEqual(progress.where(self.PHASES, "03"), ("Green (code)", 3, 3))
        self.assertEqual(progress.where(self.PHASES, "qa-02"), ("Red", 1, 1))
        self.assertEqual(progress.where(self.PHASES, "zz"), ("", 0, 0))

    def test_targeted_criteria_from_text(self):
        got = progress.targeted_criteria(self.CRITERIA, "`check_contract` (Green de C6, C7)")
        self.assertEqual(got, ["C6+C7 : check_contract"])
        self.assertEqual(progress.targeted_criteria(self.CRITERIA, "rien"), [])

    def test_render_explains_step_in_clear(self):
        cfg = {"title": "T", "phases": self.PHASES, "criteria": {}, "checks": {}}
        states = {"qa-02": "done", "01": "done", "02": "done", "03": "running"}
        now = {"step": "03", "agent": "code-local", "model": "", "title": "check_contract",
               "goal": "", "signals": [], "phase": "Green (code)", "position": 3, "size": 3,
               "criteria": ["C6+C7 : check_contract"]}
        infos = {"03": {"agent": "code-local", "title": "titre clair trois", "goal": ""}}
        page = progress.render(cfg, {"states": states, "criteria": {}, "outcomes": [], "checks": {}, "now": now, "infos": infos})
        self.assertIn("étape 3 sur 3", page)
        self.assertIn("Green (code)", page)
        self.assertIn("Critères visés", page)
        self.assertIn("C6+C7 : check_contract", page)
        self.assertIn("titre clair trois", page)


class Discovery(unittest.TestCase):
    def test_unlisted_steps_go_to_extra_phase_in_order(self):
        phases = {"A": ["01", "qa-01a", "qa-01b"]}
        files = ["01", "02", "06", "qa-01", "qa-01a", "qa-01b", "qa-09"]
        got = progress.with_unlisted(phases, files)
        self.assertEqual(got["A"], ["01", "qa-01a", "qa-01b"])
        self.assertEqual(got["Ajoutées en cours de run"], ["02", "06", "qa-09"])

    def test_nothing_unlisted_keeps_phases(self):
        phases = {"A": ["01"]}
        self.assertEqual(progress.with_unlisted(phases, ["01"]), {"A": ["01"]})

    def test_load_config_includes_discovered_steps(self):
        with tempfile.TemporaryDirectory() as d:
            team = Path(d)
            (team / "steps").mkdir()
            (team / "progress.json").write_text(json.dumps({"phases": {"P": ["a"]}}))
            for n in ("a.md", "b.md"):
                (team / "steps" / n).write_text("x")
            self.assertEqual(progress.load_config(team)["phases"]["Ajoutées en cours de run"], ["b"])


class Config(unittest.TestCase):
    def test_fallback_phase_from_steps_dir(self):
        with tempfile.TemporaryDirectory() as d:
            team = Path(d)
            (team / "steps").mkdir()
            for n in ("02.md", "01.md"):
                (team / "steps" / n).write_text("x")
            cfg = progress.load_config(team)
            self.assertEqual(cfg["phases"], {"Étapes": ["01", "02"]})
            self.assertEqual(cfg["criteria"], {})

    def test_config_file_overrides(self):
        with tempfile.TemporaryDirectory() as d:
            team = Path(d)
            (team / "progress.json").write_text(json.dumps({"title": "T", "phases": {"P": ["a"]}}))
            cfg = progress.load_config(team)
            self.assertEqual((cfg["title"], cfg["phases"]), ("T", {"P": ["a"]}))


class Render(unittest.TestCase):
    def test_render_contains_counts_and_escapes(self):
        cfg = {"title": "<T>", "phases": {"P": ["a", "b"]}, "criteria": {"C1": {"label": "L", "tests": ["t"]}}, "checks": {}}
        data = {"states": {"a": "done", "b": "running"}, "criteria": {"C1": {"passed": 1, "total": 2}}, "outcomes": [("x", "PASSED")], "checks": {}}
        data["now"] = {"step": "b", "agent": "code-local", "model": "Qwen4", "title": "titre <b>", "goal": "but", "signals": ["12:00 a → b"]}
        page = progress.render(cfg, data)
        self.assertIn("En cours", page)
        self.assertIn("code-local", page)
        self.assertIn("titre &lt;b&gt;", page)
        self.assertIn("12:00 a → b", page)
        self.assertIn("1/2", page)
        self.assertIn("&lt;T&gt;", page)
        self.assertIn('class="chip running"', page)


if __name__ == "__main__":
    unittest.main()
