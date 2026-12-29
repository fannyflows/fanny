#!/usr/bin/env python3
"""Validates every flow catalog in the repository against spec/schema/1.0.json.

Covers catalog files (example and test fixtures) and catalog JSON embedded
in test sources. Needs the `jsonschema` package.
"""

import json
import pathlib
import re
import subprocess
import sys

from jsonschema import Draft202012Validator

ROOT = pathlib.Path(__file__).resolve().parent.parent
SCHEMA = ROOT / "spec/schema/1.0.json"

# Inline test catalogs that are invalid on purpose, by file and a snippet.
INTENTIONALLY_INVALID = [
    ("test/src/engine/flow_catalog_loader_test.dart", '"flows": "not a list"'),
    ("test/src/engine/flow_catalog_skip_test.dart", '"name":"No id"'),
    ("test/src/engine/step_evidence_test.dart", '{"flows":[null,'),
]


def tracked(pattern):
    out = subprocess.run(
        ["git", "ls-files", pattern],
        cwd=ROOT,
        check=True,
        capture_output=True,
        text=True,
    ).stdout
    return [line for line in out.splitlines() if line]


def is_catalog(value):
    return isinstance(value, dict) and "flows" in value


def file_catalogs():
    for path in tracked("*.json"):
        # Schema sources; conformance wrappers are handled separately.
        if path.startswith(("spec/schema/", "schema/", "spec/conformance/")):
            continue
        # Vendored demo catalogs served on the website (not this repo's
        # executable catalogs). index.json is a manifest, not a flow catalog.
        if path.startswith("website/public/flows/"):
            continue
        try:
            value = json.loads((ROOT / path).read_text(encoding="utf-8"))
        except json.JSONDecodeError:
            if "dev_flows" in path or "fixtures" in path:
                raise
            continue
        if is_catalog(value):
            yield path, value


def _prepared_conformance_catalog(case):
    catalog = case.get("catalog")
    if not is_catalog(catalog):
        return None
    # Conformance fixtures may use "__other__" for when.platform; rewrite
    # to a real enum value before schema validation.
    text = json.dumps(catalog).replace('"__other__"', '"ios"')
    return json.loads(text)


def conformance_catalogs():
    """Valid conformance catalogs (skips version rejects and schemaError cases)."""
    root = ROOT / "spec" / "conformance" / "cases"
    if not root.is_dir():
        return
    for path in sorted(root.glob("*.json")):
        case = json.loads(path.read_text(encoding="utf-8"))
        expect = case.get("expect") or {}
        # Version rejects have no schema obligation; schemaError is checked
        # separately and must fail Draft 2020-12 validation.
        if expect.get("catalogError") or expect.get("schemaError"):
            continue
        catalog = _prepared_conformance_catalog(case)
        if catalog is None:
            continue
        yield f"spec/conformance/cases/{path.name}", catalog


def schema_error_conformance_catalogs():
    """Conformance catalogs that must fail schema validation."""
    root = ROOT / "spec" / "conformance" / "cases"
    if not root.is_dir():
        return
    for path in sorted(root.glob("*.json")):
        case = json.loads(path.read_text(encoding="utf-8"))
        expect = case.get("expect") or {}
        if not expect.get("schemaError"):
            continue
        catalog = _prepared_conformance_catalog(case)
        if catalog is None:
            continue
        yield f"spec/conformance/cases/{path.name}", catalog


TRIPLE = re.compile(r"(r?)'''(.*?)'''|(r?)\"\"\"(.*?)\"\"\"", re.S)
SINGLE = re.compile(r"(r?)'((?:\\.|[^'\\\n])*)'")


def dart_strings(source):
    """Yields (offset, text) for string literals, joining adjacent ones."""
    spans = []
    for m in TRIPLE.finditer(source):
        raw = m.group(1) if m.group(2) is not None else m.group(3)
        body = m.group(2) if m.group(2) is not None else m.group(4)
        spans.append((m.start(), m.end()))
        yield m.start(), body if raw else unescape(body)

    pending = None
    for m in SINGLE.finditer(source):
        if any(a <= m.start() < b for a, b in spans):
            continue
        text = m.group(2) if m.group(1) else unescape(m.group(2))
        if pending and source[pending[1] : m.start()].strip() == "":
            pending = (pending[0], m.end(), pending[2] + text)
            continue
        if pending:
            yield pending[0], pending[2]
        pending = (m.start(), m.end(), text)
    if pending:
        yield pending[0], pending[2]


def unescape(text):
    return re.sub(
        r"\\(.)",
        lambda m: {"n": "\n", "t": "\t"}.get(m.group(1), m.group(1)),
        text,
    )


def inline_test_catalogs():
    seen_invalid = set()
    for path in tracked("*.dart"):
        if "/test/" not in f"/{path}":
            continue
        source = (ROOT / path).read_text(encoding="utf-8")
        for offset, text in dart_strings(source):
            body = text.strip()
            if not body.startswith("{") or '"flows"' not in body:
                continue
            try:
                value = json.loads(body)
            except json.JSONDecodeError:
                # Malformed JSON fixtures and interpolated strings.
                continue
            if not is_catalog(value):
                continue
            skip = next(
                (
                    (p, s)
                    for p, s in INTENTIONALLY_INVALID
                    if p == path and s in body
                ),
                None,
            )
            if skip:
                seen_invalid.add(skip)
                continue
            line = source.count("\n", 0, offset) + 1
            yield f"{path}:{line}", value
    for entry in INTENTIONALLY_INVALID:
        if entry not in seen_invalid:
            sys.exit(f"Stale INTENTIONALLY_INVALID entry: {entry}")


def main():
    schema = json.loads(SCHEMA.read_text(encoding="utf-8"))
    Draft202012Validator.check_schema(schema)
    validator = Draft202012Validator(schema)

    failures = 0
    counts = {}
    for name, source in (
        ("files", file_catalogs()),
        ("inline tests", inline_test_catalogs()),
        ("conformance", conformance_catalogs()),
    ):
        counts[name] = 0
        for where, catalog in source:
            counts[name] += 1
            for error in validator.iter_errors(catalog):
                failures += 1
                at = "/".join(str(p) for p in error.absolute_path)
                print(f"{where}: /{at}: {error.message}")

    schema_error_cases = 0
    for where, catalog in schema_error_conformance_catalogs():
        schema_error_cases += 1
        errors = list(validator.iter_errors(catalog))
        if not errors:
            failures += 1
            print(
                f"{where}: expected schemaError, but catalog passed "
                "spec/schema/1.0.json"
            )

    if (
        not counts["files"]
        or not counts["inline tests"]
        or not counts["conformance"]
        or not schema_error_cases
    ):
        sys.exit(
            f"No catalogs found: {counts}, "
            f"schemaError={schema_error_cases}"
        )
    print(
        ", ".join(f"{n} {k}" for k, n in counts.items())
        + f", {schema_error_cases} schemaError"
    )
    if failures:
        sys.exit(f"{failures} schema violation(s)")


if __name__ == "__main__":
    main()
