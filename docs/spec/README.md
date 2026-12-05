# Decision records

Committed, append-only history of decisions that bind future work.

Scope test: **does the decision change the app's architecture, domain
data flow, screen wiring, or CI pipeline design? If yes, it gets a
record.** Routine per-task design details live in their issues
instead; decisions whose rationale is already fully written in
AGENTS.md only get a record when they change.

## What does NOT get a record

- SDLC/agent/skill/plan/process decisions
- Git workflow and history rules
- Naming/branding chores
- Build-tool chores

Those live in AGENTS.md, docs/git-workflow.md, or the task issue
itself.

## Process

1. The orchestrator drafts a record during the brainstorm, while the
   alternatives and the why are fresh.
2. The record travels to the executor inside the task issue's Context
   as a fenced block naming the target path. A decision with no code
   task rides a tiny `docs:` issue through the same pipeline.
3. The executor commits the record file on the task branch alongside
   the change it documents, and adds the record's row to the Index
   below in the same commit.

## Rules

- One file per decision: `NNNN-<kebab-slug>.md`, zero-padded, strictly
  sequential (next = highest existing + 1).
- A record is immutable once accepted — except its **Status** line. To
  reverse a decision, write a new record that names the old one in its
  Context and flip the old record's Status to `superseded by NNNN`.
- Records may restate rules from AGENTS.md or docs/git-workflow.md but
  must not contradict them; their added value is the why and the
  alternatives considered.

## Template

```markdown
# NNNN. <Decision title>

**Status:** accepted
**Date:** YYYY-MM-DD

## Context
<The situation that forced a decision, and the prior state.>

## Decision
<What was decided, stated so a future agent can follow it as a rule.>

## Alternatives considered
<The real alternatives and why they lost.>

## Consequences
<What this binds future work to; what becomes easier or harder.>
```

## Index

| # | Title | Date | Status |
|---|-------|------|--------|
| 0004 | BesideObject clues mean the same room | 2026-11-21 | accepted |
| 0006 | Quality gate pipeline (format, lints, CRAP ratchet) | 2026-11-22 | accepted |
| 0007 | Deduction-chain case verification | 2026-11-28 | accepted |
| 0008 | Pre-generated case pool for new cases | 2026-11-28 | accepted (daily-determinism clause superseded by 0023) |
| 0009 | Object clue kinds and the direction-card cap | 2026-11-28 | accepted |
| 0010 | Object cards mean the item type | 2026-11-28 | accepted |
| 0011 | No card entailed by the guest's own cards | 2026-11-29 | accepted |
| 0012 | No card entailed by picked cards plus the visible map | 2026-11-29 | accepted |
| 0013 | Possible-room closure replaces shape-chasing | 2026-11-30 | accepted |
| 0014 | Rooms hold several guests; the victim's room keeps one | 2026-11-30 | accepted |
| 0015 | No victim-row cards; cap direct room pins; add row, column and same-room cards | 2026-12-01 | accepted |
| 0016 | Murderer-ambiguity gate on standard and hard | 2026-12-02 | accepted (thresholds superseded in part by 0021) |
| 0019 | Natural furniture placement | 2026-12-03 | accepted |
| 0020 | Corner and alone-in-room clues, harder hard mix | 2026-12-03 | accepted |
| 0021 | Candidate gate thresholds and the positional-clue cap | 2026-12-03 | accepted |
| 0022 | Game history: whole-game snapshots, capped, in preferences | 2026-12-04 | accepted |
| 0023 | On-demand daily case with a (date, case) cache | 2026-12-05 | accepted |
| 0024 | Naming standard and lint-set extension | 2026-12-05 | accepted |

Scope narrowed 2026-11-22: non-architecture records 0001–0003 and 0005–0007 were removed — recoverable from git history.
