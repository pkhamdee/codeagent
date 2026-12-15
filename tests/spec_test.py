#!/usr/bin/env python3
"""The factory's layout is a valid Open Factory Spec tree: python3 tests/spec_test.py

Validates factory.yaml, every worker, scorer, benchmark suite and benchmark task against the JSON
Schemas pinned in vendor/open-factory-spec/schemas, and checks that the factory's own small YAML
reader (skills/factory/scripts/yamlite.py, which the scripts use so they need nothing installed)
reads each of those files exactly as PyYAML does.

Needs PyYAML and jsonschema. Without them it says so and exits 0, unless SPEC_TEST_REQUIRED=1 (CI
sets it). The cross-file rules of the spec (one foreman, stages and workers that exist, tasks that
match their files) need neither and are in tests/contract_test.py.
"""
import json
import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "skills" / "factory" / "scripts"))
import yamlite  # noqa: E402

try:
    import yaml
    from jsonschema import Draft202012Validator
    from referencing import Registry, Resource
except ImportError as e:
    print(f"spec: skipped ({e}). Install PyYAML and jsonschema to validate against the spec's schemas.")
    sys.exit(1 if os.environ.get("SPEC_TEST_REQUIRED") == "1" else 0)

SCHEMAS = ROOT / "vendor" / "open-factory-spec" / "schemas"
docs = {p.name: json.loads(p.read_text()) for p in SCHEMAS.glob("*.json")}
registry = Registry().with_resources(
    [(d.get("$id", n), Resource.from_contents(d)) for n, d in docs.items()] + [(n, Resource.from_contents(d)) for n, d in docs.items()])
problems, checked = [], 0


def front(text):
    head = text[4:].split("\n---\n", 1)[0] if text.startswith("---\n") else None
    return None if head is None else (yaml.safe_load(head) or {})


def check(rel, schema, frontmatter=False):
    global checked
    text = (ROOT / rel).read_text()
    want = front(text) if frontmatter else yaml.safe_load(text)
    if want is None:
        problems.append(f"{rel}: no YAML frontmatter")
        return
    try:
        got = yamlite.frontmatter(text)[0] if frontmatter else yamlite.load(text)
    except ValueError as e:
        problems.append(f"{rel}: yamlite refuses it: {e}")
        got = want
    if got != want:
        problems.append(f"{rel}: yamlite reads it differently from PyYAML")
    for err in sorted(Draft202012Validator(docs[schema], registry=registry).iter_errors(want), key=lambda e: list(e.path)):
        problems.append(f"{rel}: {'/'.join(str(x) for x in err.path) or '(root)'}: {err.message[:200]}")
    checked += 1


check("factory.yaml", "factory.schema.json")
for p in sorted((ROOT / "workers").glob("*/worker.md")):
    check(p.relative_to(ROOT), "worker.schema.json", frontmatter=True)
for p in sorted((ROOT / "scorers").glob("*/scorer.md")):
    check(p.relative_to(ROOT), "scorer.schema.json", frontmatter=True)
for p in sorted((ROOT / "benchmarks").glob("*/suite.yaml")):
    check(p.relative_to(ROOT), "benchmark-suite.schema.json")
for p in sorted((ROOT / "benchmarks").glob("*/tasks/*.yaml")):
    check(p.relative_to(ROOT), "benchmark-task.schema.json")
for line in problems:
    print(line)
print(f"spec: {checked} files, {len(problems)} problems")
sys.exit(1 if problems else 0)
