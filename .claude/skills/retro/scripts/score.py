#!/usr/bin/env python3
"""Record and read the factory's scores: how each stage did, product after product.

  score.py record <scorer.md> <product-slug> <label> "<evidence>"   append one row to learnings/scores.tsv
  score.py trend                                                    pass rate and recent labels per scorer
  score.py check <scorer.md>...                                     validate scorer files (the tests use it)

A scorer (scorers/<slug>.md in the factory root) is a rubric for one stage, borrowed from the Open
Factory Spec: a fixed set of labels, each with a score in [0, 1], and a passing score. The `scorer`
seat reads a finished product's record and picks one label; this script refuses any label the
rubric does not offer, so a judge cannot invent a grade. Scores are advisory: no gate reads them.
They give retro a number to compare across products instead of one run's prose.
"""
import datetime
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]
TSV = ROOT / "learnings" / "scores.tsv"
HEAD = "date\tproduct\tfactory\tscorer\tstage\tlabel\tscore\tpass\tevidence\n"
KEYS = {"name", "stage", "reads", "passing", "labels"}


def parse(path):
    """Return (meta, body) of a scorer file. meta['labels'] is [(value, score, description)]. Raises ValueError."""
    text = Path(path).read_text().replace("\r\n", "\n").replace("\r", "\n")
    parts = text.split("\n---\n", 1)
    if not text.startswith("---\n") or len(parts) != 2:
        raise ValueError("must start with a '---' frontmatter block closed by '---'")
    front, body = parts[0][4:], parts[1].strip()
    meta, labels, in_labels = {}, [], False
    for n, line in enumerate(front.split("\n"), 2):
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if in_labels and line.lstrip().startswith("- "):
            cells = [c.strip() for c in line.lstrip()[2:].split("|")]
            if len(cells) != 3 or not cells[0] or not cells[2]:
                raise ValueError(f"line {n}: a label is '- <value> | <score> | <description>'")
            try:
                score = float(cells[1])
            except ValueError:
                raise ValueError(f"line {n}: score '{cells[1]}' is not a number")
            labels.append((cells[0], score, cells[2]))
            continue
        key, sep, val = line.partition(":")
        key = key.strip()
        if not sep or key not in KEYS:
            raise ValueError(f"line {n}: unknown key '{key}' (known: {', '.join(sorted(KEYS))})")
        if key in meta:
            raise ValueError(f"line {n}: '{key}' is set twice")
        meta[key] = val.strip()
        in_labels = key == "labels"
    missing = KEYS - meta.keys()
    if missing:
        raise ValueError(f"missing: {', '.join(sorted(missing))}")
    try:
        passing = float(meta["passing"])
    except ValueError:
        raise ValueError(f"passing '{meta['passing']}' is not a number")
    values = [v for v, _, _ in labels]
    if len(labels) < 2 or len(set(values)) != len(values):
        raise ValueError("needs at least two labels, each value once")
    if not all(0 <= s <= 1 for _, s, _ in labels) or not 0 <= passing <= 1:
        raise ValueError("scores and passing are in [0, 1]")
    if not any(s >= passing for _, s, _ in labels) or not any(s < passing for _, s, _ in labels):
        raise ValueError("needs a label at or above passing and one below it")
    if not body:
        raise ValueError("the rubric (the text after the frontmatter) is empty")
    meta["passing"], meta["labels"], meta["reads"] = passing, labels, meta["reads"].split()
    return meta, body


def record(scorer, product, label, evidence):
    meta, _ = parse(scorer)
    scores = {v: s for v, s, _ in meta["labels"]}
    if label not in scores:
        sys.exit(f"error: '{label}' is not a label of {meta['name']}. Choose one of: {', '.join(scores)}")
    evidence = " ".join(evidence.split())
    if not evidence:
        sys.exit("error: a score needs its evidence: the file and line, or the decision row, it rests on")
    sha = subprocess.run(["git", "-C", str(ROOT), "rev-parse", "--short", "HEAD"],
                         capture_output=True, text=True).stdout.strip() or "-"
    new = not TSV.exists()
    with TSV.open("a") as f:
        if new:
            f.write(HEAD)
        ok = "yes" if scores[label] >= meta["passing"] else "no"
        f.write("\t".join([datetime.date.today().isoformat(), product, sha, meta["name"], meta["stage"],
                           label, f"{scores[label]:g}", ok, evidence]) + "\n")
    print(f"SCORED {meta['name']}: {label} ({scores[label]:g}, pass: {ok})")


def trend():
    if not TSV.exists():
        print("no scores yet")
        return
    rows = [l.split("\t") for l in TSV.read_text().splitlines()[1:] if l.strip()]
    by = {}
    for r in rows:
        by.setdefault(r[3], []).append(r)
    for name, rs in sorted(by.items()):
        passed = sum(r[7] == "yes" for r in rs)
        recent = ", ".join(f"{r[1]}={r[5]}" for r in rs[-5:])
        print(f"{name} [{rs[0][4]}]: {passed}/{len(rs)} pass; recent: {recent}")


def main(argv):
    if len(argv) >= 2 and argv[0] == "check":
        bad = 0
        for p in argv[1:]:
            try:
                parse(p)
            except (ValueError, OSError) as e:
                print(f"{p}: {e}")
                bad = 1
        return bad
    if len(argv) == 5 and argv[0] == "record":
        try:
            record(*argv[1:])
        except (ValueError, OSError) as e:
            sys.exit(f"error: {argv[1]}: {e}")
        return 0
    if argv == ["trend"]:
        trend()
        return 0
    print(__doc__.split("\n\n")[1], file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
