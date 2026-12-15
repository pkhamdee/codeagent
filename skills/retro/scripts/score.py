#!/usr/bin/env python3
"""Record and read the factory's scores: how each stage did, product after product.

  score.py record <scorer.md> <product-slug> <label> "<evidence>"   append one row to learnings/scores.tsv
  score.py trend                                                    pass rate and recent labels per scorer
  score.py check <scorer.md>...                                     validate scorer files (the tests use it)

A scorer (scorers/<slug>/scorer.md in the factory root, in the Open Factory Spec's format) is a
rubric for one stage: a fixed set of labels, each with a score in [0, 1], and a passing score. The `scorer`
seat reads a finished product's record and picks one label; this script refuses any label the
rubric does not offer, so a judge cannot invent a grade. Scores are advisory: no gate reads them.
They give retro a number to compare across products instead of one run's prose.
"""
import datetime
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
TSV = ROOT / "learnings" / "scores.tsv"
HEAD = "date\tproduct\tfactory\tscorer\tstage\tlabel\tscore\tpass\tevidence\n"
sys.path.insert(0, str(ROOT / "skills" / "factory" / "scripts"))
import yamlite  # noqa: E402

KEYS = {"name", "description", "stages", "labels", "passingScore", "samplingRate", "x-codeagent"}


def parse(path):
    """Return (meta, body) of a scorer file. meta: name, stages, labels [(value, score, description)],
    passing, reads. Raises ValueError."""
    meta, body = yamlite.frontmatter(Path(path).read_text())
    unknown = sorted(k for k in meta if k not in KEYS and not k.startswith("x-"))
    if unknown:
        raise ValueError(f"unknown key '{unknown[0]}' (known: {', '.join(sorted(KEYS))})")
    missing = sorted({"name", "stages", "labels", "passingScore"} - meta.keys())
    if missing:
        raise ValueError(f"missing: {', '.join(missing)}")
    num = lambda v: isinstance(v, (int, float)) and not isinstance(v, bool)   # noqa: E731
    if not isinstance(meta["name"], str) or not meta["name"].strip():
        raise ValueError("name must be text")
    stages = meta["stages"]
    if not isinstance(stages, list) or not stages or not all(isinstance(x, str) and x for x in stages):
        raise ValueError("stages is a list of blueprint stage names")
    labels = []
    for item in meta["labels"] if isinstance(meta["labels"], list) else []:
        if not isinstance(item, dict) or not isinstance(item.get("value"), str) or not num(item.get("score")) \
                or not isinstance(item.get("description"), str) or set(item) - {"value", "score", "description"}:
            raise ValueError("a label is 'value' (text), 'score' (a number) and 'description' (text)")
        labels.append((item["value"], float(item["score"]), item["description"]))
    if not num(meta["passingScore"]):
        raise ValueError(f"passingScore '{meta['passingScore']}' is not a number")
    passing = float(meta["passingScore"])
    values = [v for v, _, _ in labels]
    if len(labels) < 2 or len(set(values)) != len(values):
        raise ValueError("needs at least two labels, each value once")
    if not all(0 <= s <= 1 for _, s, _ in labels) or not 0 <= passing <= 1:
        raise ValueError("scores and passingScore are in [0, 1]")
    if not any(s >= passing for _, s, _ in labels) or not any(s < passing for _, s, _ in labels):
        raise ValueError("needs a label at or above passingScore and one below it")
    if not body.strip():
        raise ValueError("the rubric (the text after the frontmatter) is empty")
    reads = (meta.get("x-codeagent") or {}).get("reads")
    if not isinstance(reads, list) or not reads or not all(isinstance(r, str) for r in reads):
        raise ValueError("x-codeagent.reads lists the files the scorer reads, relative to the product clone")
    return {"name": meta["name"], "stages": stages, "labels": labels, "passing": passing, "reads": reads}, body.strip()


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
        f.write("\t".join([datetime.date.today().isoformat(), product, sha, meta["name"], " ".join(meta["stages"]),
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
