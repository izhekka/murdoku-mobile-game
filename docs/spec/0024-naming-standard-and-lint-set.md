# 0024. Naming standard and lint-set extension

**Status:** accepted
**Date:** 2026-12-05

## Context

Issue #33's curated lint set (ADR 0006) enforces mechanical style but not name
quality; the owner finds current variable/method/class names below a senior
clean-code bar. Dart lints cannot check semantic name meaning, and a mass
doc-comment requirement (`public_member_api_docs`) was declined — names should
carry the meaning themselves.

## Decision

Adopt a written naming standard in docs/code-guidelines.md — intention-
revealing, full-word, self-documenting public members (member and parameter
names carry the meaning; doc comments only where a name cannot), domain
vocabulary, searchable names, files named for their primary declaration — and
extend the lint set with what is mechanically checkable:
`type_annotate_public_apis`, `prefer_final_locals`, `strict-raw-types`. Apply
the standard to the existing code in one behavior-preserving rename sweep
(lib/ + tests).

## Alternatives considered

`public_member_api_docs` (hundreds of doc comments; self-documenting names
replace the need); `very_good_analysis`/DCM (rejected in ADR 0006); guidelines
only, no lint additions (weakest enforcement for the mechanically checkable
part).

## Consequences

New code is reviewed against the naming standard (guideline + review matter);
the lint set grows by three rules; stored data is unaffected (rename-only
sweep: JSON/prefs keys byte-stable, generation byte-identical); future renames
follow the same bar.
