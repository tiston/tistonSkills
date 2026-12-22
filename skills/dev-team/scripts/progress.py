#!/usr/bin/env python3
"""Page d'avancement d'un run dev-team : .team/<slug>/progress.html, rafraîchie seule.

Usage (depuis la racine du repo) : progress.py <slug> [--watch] [--interval N]
Sources : steps/*.md, lignes « STATUT <étape> : finie|bloquée… » des reports/*.md,
sortie de la commande de tests (lignes « PASSED|FAILED chemin::test », pytest -rA).
Config facultative : .team/<slug>/progress.json
  {"title": "...",
   "phases": {"Titre": ["00", "qa-01"]},
   "criteria": {"C1": {"label": "Table", "tests": ["test_routes"]}},
   "test_cmd": ["uv", "run", "pytest", "-q", "--tb=no", "-rA"],
   "checks": {"C11": {"label": "Qualité", "cmds": [["uv", "run", "ruff", "check"]]}}}
Sans config : une phase « Étapes » (steps/*.md triés), pas de critères, pas de tests.
"""
from __future__ import annotations

import argparse
import html
import json
import re
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path

LABELS = {"done": "fait", "running": "en cours", "blocked": "bloqué", "todo": "à faire"}


def parse_statuts(text):
    return {s: v.strip() for s, v in re.findall(r"^STATUT (\S+) : (.+)$", text, re.M)}


def step_states(order, statuts, files):
    states, running_taken = {}, False
    for step in order:
        value = statuts.get(step, "")
        if value.startswith("finie"):
            states[step] = "done"
        elif value.startswith("bloqu"):
            states[step] = "blocked"
        elif step in files and not running_taken:
            states[step], running_taken = "running", True
        else:
            states[step] = "todo"
    return states


def parse_outcomes(output):
    pairs = re.findall(r"^(PASSED|FAILED|ERROR) (\S+)", output, re.M)
    return [(node, status) for status, node in pairs]


def criteria_results(criteria, outcomes):
    result = {key: {"passed": 0, "total": 0} for key in criteria}
    for node, status in outcomes:
        stem = Path(node.split("::")[0]).stem
        for key, spec in criteria.items():
            if stem in spec["tests"]:
                result[key]["total"] += 1
                result[key]["passed"] += status == "PASSED"
    return result


def step_info(team, step):
    """Agent, titre et but d'une étape, lus dans steps/<étape>.md (titre « # Étape N (agent) : titre »)."""
    info = {"agent": "", "title": step, "goal": ""}
    path = team / "steps" / f"{step}.md"
    if not path.exists():
        return info
    lines = path.read_text().splitlines()
    heading = next((ln[1:].strip() for ln in lines if ln.startswith("# ")), "")
    match = re.match(r"^.*?\(([^)]+)\)\s*:\s*(.+)$", heading)
    if match:
        info["agent"], info["title"] = match.group(1), match.group(2)
    elif heading:
        info["title"] = heading
    goal = next((ln.split(":", 1)[1].strip() for ln in lines if ln.startswith("But :")), "")
    info["goal"] = goal[:240]
    return info


def agent_model(team, agent):
    path = team / "team.md"
    if not agent or not path.exists():
        return ""
    for line in path.read_text().splitlines():
        match = re.match(r"^- (\S+) : (.+)$", line)
        if match and match.group(1) == agent:
            return re.sub(r"\s*\([^)]*\)\s*$", "", match.group(2).strip())
    return ""


def recent_signals(team, count=5):
    path = team / "signals.md"
    if not path.exists():
        return []
    return [ln for ln in path.read_text().splitlines() if ln.strip()][-count:]


def where(phases, step):
    """(titre de phase, rang de l'étape dans la phase, taille de la phase), ou ("", 0, 0)."""
    for title, steps in phases.items():
        if step in steps:
            return title, steps.index(step) + 1, len(steps)
    return "", 0, 0


def targeted_criteria(criteria, text):
    """Critères de la config dont un identifiant (« C6+C7 » = C6 et C7) figure dans le texte."""
    found = set(re.findall(r"\bC\d+\b", text))
    return [
        f"{key} : {spec['label']}"
        for key, spec in criteria.items()
        if found & set(key.split("+"))
    ]


EXTRA_PHASE = "Ajoutées en cours de run"


def with_unlisted(phases, files):
    """Ajoute les étapes présentes dans steps/ mais absentes des phases (ordre trié).

    Un fichier qui n'est que le préfixe d'une étape listée (qa-01 pour qa-01a) est le parent
    découpé : on l'ignore.
    """
    listed = {s for steps in phases.values() for s in steps}
    extra = [
        f for f in sorted(files)
        if f not in listed and not any(s.startswith(f) for s in listed)
    ]
    return {**phases, EXTRA_PHASE: extra} if extra else dict(phases)


def percent(done, total):
    return round(100 * done / total) if total else 0


def load_config(team):
    cfg = {"title": team.name, "phases": None, "criteria": {}, "test_cmd": None, "checks": {}}
    path = team / "progress.json"
    if path.exists():
        cfg.update(json.loads(path.read_text()))
    files = [p.stem for p in (team / "steps").glob("*.md")]
    if not cfg["phases"]:
        cfg["phases"] = {"Étapes": sorted(files)}
    else:
        cfg["phases"] = with_unlisted(cfg["phases"], files)
    return cfg


def run(cmd, cwd):
    try:
        proc = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, timeout=300)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return 1, str(exc)
    return proc.returncode, proc.stdout + proc.stderr


def collect(team, cfg, root):
    statuts = {}
    for report in sorted((team / "reports").glob("*.md")):
        statuts.update(parse_statuts(report.read_text()))
    files = {p.stem for p in (team / "steps").glob("*.md")}
    order = [s for steps in cfg["phases"].values() for s in steps]
    outcomes = parse_outcomes(run(cfg["test_cmd"], root)[1]) if cfg["test_cmd"] else []
    checks = {
        key: all(run(cmd, root)[0] == 0 for cmd in spec["cmds"])
        for key, spec in cfg["checks"].items()
    }
    states = step_states(order, statuts, files)
    running = next((s for s in order if states[s] == "running"), None)
    now = None
    if running:
        info = step_info(team, running)
        phase, position, size = where(cfg["phases"], running)
        now = {"step": running, "model": agent_model(team, info["agent"]), **info}
        now.update(phase=phase, position=position, size=size, signals=recent_signals(team))
        now["criteria"] = targeted_criteria(cfg["criteria"], info["title"] + " " + info["goal"])
    return {
        "now": now,
        "infos": {s: step_info(team, s) for s in order},
        "states": states,
        "criteria": criteria_results(cfg["criteria"], outcomes),
        "outcomes": outcomes,
        "checks": checks,
    }


def bar(pct):
    return f'<div class="bar"><i style="width:{pct}%"></i></div>'


def render(cfg, data):
    e, states = html.escape, data["states"]
    done = sum(v == "done" for v in states.values())
    passed = sum(s == "PASSED" for _, s in data["outcomes"])
    phases = ""
    for title, steps in cfg["phases"].items():
        d = sum(states[s] == "done" for s in steps)
        infos = data.get("infos", {})
        chips = "<ul class=\"steps\">" + "".join(
            f'<li><span class="chip {states[s]}" title="{LABELS[states[s]]}">{e(s)}</span> '
            f"{e(infos.get(s, {}).get('title', s))}"
            + (f" <small>{e(infos[s]['agent'])}</small>" if infos.get(s, {}).get("agent") else "")
            + "</li>"
            for s in steps
        ) + "</ul>"
        phases += (
            f"<section><h3>{e(title)} <small>{d}/{len(steps)}</small></h3>"
            f"{bar(percent(d, len(steps)))}<div>{chips}</div></section>"
        )
    cells = ""
    for key, spec in cfg["criteria"].items():
        c = data["criteria"][key]
        cls = "todo" if not c["total"] else ("done" if c["passed"] == c["total"] else "red")
        cells += (
            f'<div class="cell {cls}"><b>{e(key)}</b> {e(spec["label"])}<br>'
            f'<small>{c["passed"]}/{c["total"]} tests verts</small></div>'
        )
    for key, ok in data["checks"].items():
        label = e(cfg["checks"][key]["label"])
        cells += (
            f'<div class="cell {"done" if ok else "red"}"><b>{e(key)}</b> {label}<br>'
            f'<small>{"vert" if ok else "à corriger"}</small></div>'
        )
    now = data.get("now")
    panel = ""
    if now:
        who = e(now["agent"] or "agent inconnu") + (f" ({e(now['model'])})" if now["model"] else "")
        goal = f"<p>{e(now['goal'])}</p>" if now["goal"] else ""
        place = (
            f"<p>Phase <b>{e(now['phase'])}</b>, étape {now['position']} sur {now['size']} "
            f"(identifiant <code>{e(now['step'])}</code>)</p>"
            if now.get("phase")
            else f"<p>Étape <code>{e(now['step'])}</code></p>"
        )
        targets = (
            "<p>Critères visés : " + " ; ".join(e(c) for c in now["criteria"]) + "</p>"
            if now.get("criteria")
            else ""
        )
        sigs = "".join(f"<li>{e(sig)}</li>" for sig in now["signals"])
        sigs = f"<details open><summary>Derniers signaux</summary><ul>{sigs}</ul></details>" if sigs else ""
        panel = (
            f'<section class="now"><h2>En cours</h2><p><b>{who}</b> travaille sur '
            f"<b>{e(now['title'])}</b></p>{place}{targets}{goal}{sigs}</section>"
        )
    tests = f" · Tests : <b>{passed}/{len(data['outcomes'])}</b> verts" if data["outcomes"] else ""
    grid = f'<h2>Critères</h2><div class="grid">{cells}</div>' if cells else ""
    now = datetime.now().strftime("%d/%m/%Y %H:%M:%S")
    css = (
        "body{font:15px system-ui;max-width:900px;margin:2rem auto;padding:0 1rem;color:#1d2433}"
        ".bar{background:#e6e9ef;border-radius:6px;height:12px;overflow:hidden}"
        ".bar i{display:block;height:100%;background:#2e9e5b}"
        ".chip{display:inline-block;margin:.3rem .3rem 0 0;padding:.15rem .6rem;"
        "border-radius:12px;font-size:13px;color:#fff}"
        ".done{background:#2e9e5b}.running{background:#e0a100}"
        ".blocked,.red{background:#d64545}.todo{background:#9aa3b2}"
        ".grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(200px,1fr));gap:.6rem}"
        ".cell{padding:.6rem;border-radius:8px;color:#fff}"
        ".steps{list-style:none;padding:0;margin:.2rem 0}.steps li{margin:.15rem 0}"
        ".now{border:2px solid #e0a100;border-radius:8px;padding:.6rem 1rem;margin:1rem 0}"
        ".now h2{margin:.2rem 0}.now li{font:13px ui-monospace,monospace}"
        "small{opacity:.85;font-weight:400}h3{margin:1.2rem 0 .4rem}"
    )
    return (
        '<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8">'
        '<meta http-equiv="refresh" content="10">'
        f"<title>Avancement {e(cfg['title'])}</title><style>{css}</style></head>"
        f"<body><h1>{e(cfg['title'])}</h1>"
        f"<p>Étapes : <b>{done}/{len(states)}</b>{tests} · mis à jour {now}</p>"
        f"{bar(percent(done, len(states)))}{panel}{phases}{grid}</body></html>"
    )


def main(argv):
    parser = argparse.ArgumentParser(description="Page d'avancement d'un run dev-team")
    parser.add_argument("slug")
    parser.add_argument("--watch", action="store_true")
    parser.add_argument("--interval", type=int, default=10)
    args = parser.parse_args(argv[1:])
    root = Path.cwd()
    team = root / ".team" / args.slug
    if not team.is_dir():
        print(f"dossier introuvable : {team}", file=sys.stderr)
        return 1
    out = team / "progress.html"
    while True:
        cfg = load_config(team)
        out.write_text(render(cfg, collect(team, cfg, root)))
        print(f"{out} mis à jour", flush=True)
        if not args.watch:
            return 0
        time.sleep(args.interval)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
