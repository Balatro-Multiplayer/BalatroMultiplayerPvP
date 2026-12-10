#!/usr/bin/env python3
"""Summarise a network-drop pair run (scripts/run_net_drop_pair.sh) into report.md.

    python3 scripts/net_report.py RUN_DIR

Lists each side's scenario checks (PASS/FAIL), its NOTE lines, whether the two
sides agree at each STATE checkpoint, and one timeline of the recorder's events
and marks from both sides plus the relay's log, timed from the network cut.
"""
import re
import sys
from pathlib import Path

SCEN = re.compile(r"BMP_SCENARIO (START|PASS|FAIL|DONE|NOTE|STATE)\s+(.*)")
PROBE = re.compile(r"BMP_PROBE (\S+) w=([\d.]+) (.*)")


def read_meta(run_dir):
    meta = {}
    path = run_dir / "meta.env"
    if path.exists():
        for line in path.read_text().splitlines():
            if "=" in line:
                k, v = line.split("=", 1)
                meta[k] = v
    return meta


def main():
    run_dir = Path(sys.argv[1])
    meta = read_meta(run_dir)
    run_id = meta.get("run_id", run_dir.name)
    t0 = float(meta["cut_epoch"]) if "cut_epoch" in meta else None

    L = ["# Network-drop run %s\n" % run_id,
         "Drop point **%s**, victim **%s**, then **%s** (offline hold %s s).\n"
         % (meta.get("drop_at"), meta.get("victim"), meta.get("after"), meta.get("hold"))]

    fails = []
    states = {}
    for role in ("host", "guest"):
        log = run_dir / ("%s-%s.lovely.log" % (run_id, role))
        L.append("## %s%s\n" % (role, " (victim)" if role == meta.get("victim") else ""))
        if not log.exists():
            L.append("No Lovely log.\n")
            continue
        for line in log.read_text(errors="replace").splitlines():
            m = SCEN.search(line)
            if not m:
                continue
            kind, rest = m.groups()
            if kind in ("PASS", "FAIL", "NOTE", "DONE"):
                L.append("- %s %s" % (kind, rest.strip()))
                if kind == "FAIL":
                    fails.append("%s: %s" % (role, rest.strip()))
            elif kind == "STATE":
                label, _, fields = rest.partition(" ")
                states.setdefault(label, {})[role] = fields.strip()
        L.append("")

    L.append("## Agreement\n")
    if not states:
        L.append("No STATE checkpoints were reached.\n")
    for label, by_role in states.items():
        h, g = by_role.get("host"), by_role.get("guest")
        if h is None or g is None:
            L.append("- %s: only %s reached it" % (label, ", ".join(by_role)))
        elif h == g:
            L.append("- %s: agree (%s)" % (label, h))
        else:
            L.append("- %s: **disagree**: host [%s], guest [%s]" % (label, h, g))
            fails.append("%s: host and guest disagree" % label)
    L.append("")

    events = []
    for probe in run_dir.glob("*.probe.log"):
        for line in probe.read_text(errors="replace").splitlines():
            m = PROBE.match(line)
            if m and " event=" in " " + m.group(3):
                events.append((float(m.group(2)), m.group(1), m.group(3)))
    relay = run_dir / "relay.log"
    if relay.exists():
        for line in relay.read_text().splitlines():
            w, _, text = line.partition(" ")
            try:
                events.append((float(w), "relay", text))
            except ValueError:
                pass
    events.sort()
    L.append("## Timeline (seconds from the network cut)\n")
    L.append("```")
    for w, who, text in events:
        if "uiboxes=" in text:
            continue
        rel = "%+8.1f" % (w - t0) if t0 else "%.1f" % w
        L.append("%s  %-6s %s" % (rel, who, text))
    L.append("```\n")

    L.insert(2, "## Failed checks\n\n" + ("\n".join("- " + f for f in fails) if fails else "None.") + "\n")
    out = run_dir / "report.md"
    out.write_text("\n".join(L) + "\n")
    print("\n".join(L[:3]))


main()
