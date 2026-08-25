# Nullable migration — developer guide

WebCore is migrating off `#nullable disable` file-by-file until every `.cs` file in the
solution is checked by the compiler's nullable analysis — every project already sets
`<Nullable>enable</Nullable>`, so removing the directive is what actually turns the checker on
for that file. We go top-down: convert files nothing else depends on first, because a file
that still says `#nullable disable` stays silent no matter what you do to it, while a file
that other *enabled* code references can immediately start warning everywhere it's used. The
plan itself — which files, grouped into which PRs, in which order — lives in
[`nullable-conversion-tree.md`](./nullable-conversion-tree.md), a generated snapshot you never
hand-edit.

This is written for someone with about 30 minutes who wants to land one small, reviewable
nullable PR, whether they're driving an AI agent or doing it by hand.

Project layout: this "Nullable Enable" folder holds the plan, prompts, and gate scripts
(`docs/`, `scripts/`); the WebCore repository itself is the `WebCore/` subfolder. Run every
`python scripts/...` command from this folder, and do git work inside `WebCore/` (or in the
worktrees the agent creates next to it).

## Before your first PR

Read these once, not per-PR:

- `WebCore/AGENTS.md` — layering rules for the whole solution (who may reference whom).
- `WebCore/.cursor/rules/webcore-backend.mdc` — the C#/.NET conventions, including the existing
  "write new code nullable-aware" expectation this migration is finishing off.
- The **"Why top-down, and what the columns mean"** section of
  [`nullable-conversion-tree.md`](./nullable-conversion-tree.md#why-top-down-and-what-the-columns-mean) —
  it explains `Tier`, `Refs`, `Enabled refs`, and the Wave A/B/C split you'll see on every PR
  row. Skim it now so you're not decoding it mid-PR.

## Pick a slice

1. Open [`nullable-conversion-tree.md`](./nullable-conversion-tree.md). Either:
   - grab a row from **Start here** (the cheapest, lowest-risk PRs — tests, console app,
     small controller slices), or
   - claim a row in an area from the **Area board** and take the *first unblocked PR listed
     for that area* (areas are worked in listed order, not cherry-picked file by file).
2. Before you start, check ADO **Feature 35737 "Nullable enable in Web"** for open child PBIs.
   The generated tree has no status column on purpose — ownership is tracked in ADO, not in
   this file. If a PBI already covers your row, don't duplicate it.
3. What the columns mean, in one line each:
   - **Tier** — distance from the top of the reference graph; 0 means no other disabled file
     depends on it, so it's free to convert right now.
   - **Refs** — how many files anywhere reference this one.
   - **Enabled refs** — of those, how many are already nullable-enabled, i.e. can warn *today*
     if you get the annotation wrong.
   - **Wave A/B/C** — A means the heuristic found zero outside references (lowest risk), B
     means 1-5, C means 6+. Work A, then B, then C within an area; land C only after the
     A/B PRs in that area are merged.
4. Watch for two special cases:
   - **Cycles** — files that reference each other in a loop must convert together in one PR;
     there's no safe partial order inside a cycle. See the [Cycles](./nullable-conversion-tree.md#cycles)
     section.
   - **Oversize atomic groups** — a cycle or partial-type group too big to fit inside the hard
     size caps below. These are listed as blocked in
     [Oversize atomic groups](./nullable-conversion-tree.md#oversize-atomic-groups) and are not
     yours to execute solo — they need a team decision on how to decompose them first.

## Two ways to work

### (a) Point an AI agent at it

Hand the agent [`nullable-conversion-prompt.md`](./nullable-conversion-prompt.md) and let it
run the 9-step playbook (worktree, baseline, ADO PBI, branch, conversion, from-scratch
validation, draft PR). Step 1 is a hard **STOP**: the agent will show you the Start-here table
and the Area board cross-referenced against open PBIs, then wait for you to answer which slice
and which PBI. You answer once, it does the rest, and you review the resulting draft PR like
any other PR — the agent doesn't merge anything for you.

### (b) Do it by hand

Same guarantees, condensed to eight steps:

1. In `WebCore/`: `git fetch origin dev` and branch off `origin/dev`.
2. Re-open the tree doc and re-check the file list for your slice hasn't already been
   converted or changed shape since it was generated — it's a snapshot, not live state.
3. Build the affected projects once, clean, and keep that log as your diagnostic baseline.
4. Remove `#nullable disable` / `#nullable enable` / `#nullable restore` from every file in the
   slice.
5. Annotate honestly — `?` where null genuinely occurs, following the do/don't list below.
6. Rebuild with `--no-incremental` after each small logical group until the diagnostic diff
   against your baseline is empty everywhere required, not just in the files you touched.
7. Commit in small, readable chunks.
8. Open a **draft** PR into `dev`, linked to a PBI under Feature 35737.

## What makes a PR reviewable

**Size caps** (hard limits, not targets):

| Condition | Max files in PR |
| --- | --- |
| Normal | 20 |
| Any file ≥ 400 lines | 8 |
| Any file ≥ 800 lines | 3 |
| Any file ≥ 1500 lines | 1 (that file alone) |
| Combined lines, multi-file slice | 1800 |

**Annotation rules**, compressed:

- Do: annotate `?` where null actually occurs; keep interface/base/override/implementation
  nullability agreeing across the whole contract; use `null!`/`!` only for a genuine
  framework-materialization case (EF, DI, serializer) with the invariant written down.
- Don't: invent defaults to silence the compiler (no swapping null for `string.Empty` or
  `[]`); don't add `required`, new constructors, throws, guards, or `??` fallbacks; don't
  touch generated code, EF migrations, model snapshots, or `*-swagger` clients; don't fix
  unrelated bugs while you're in there.
- If a slice can't close clean — some outside file starts warning and the annotation is
  correct — regroup the slice to include that dependency and re-baseline from a fresh
  worktree. Never ship, defer, or document a warning as a follow-up. A dirty slice gets
  re-planned, not merged.

**PR description must state:**

- Before/after diagnostic counts (not just the nullable-specific `CS86xx` family — the full
  diagnostic identity comparison the validation step produces).
- Every new `!` or `null!`, each with its one-line invariant.
- The remaining-`#nullable disable`-count delta (should be negative by exactly the number of
  files you converted).

## After merge

- Regenerate the plan so the next person isn't working off a stale snapshot:
  ```bash
  python scripts/nullable_plan.py
  ```
- `python scripts/nullable_plan.py --check` guards plan freshness and invariants;
  `--require-zero` is the end-state gate proving no `#nullable disable` remains.
- Golden rule: never add a new `#nullable disable` directive anywhere, for any reason. Slice
  validation enforces the exact repo-wide disable delta, so a sneaked-in directive blocks the PR.

## FAQ

**My file's conversion causes warnings in another project — what now?**
Regroup the slice to include that dependency (or its contract) and restart from a fresh
`origin/dev` worktree. Never ship or defer the warning — a slice that can't close clean gets
re-planned, not merged dirty.

**Can I fix a bug I noticed while annotating?**
No. Open a separate ticket/PR. This migration is annotation-only and behaviour-preserving;
mixing in a fix makes the diff unreviewable and breaks the "zero new diagnostics" guarantee.

**The plan row I wanted is gone, or looks stale.**
The tree doc is a generated snapshot, refreshed after merges. Re-run
`python scripts/nullable_plan.py` and re-open the file — don't trust a stale copy sitting in an
old branch or terminal scrollback.

**How do I claim work so two people don't collide?**
Open (or take) an ADO PBI under Feature 35737. That PBI *is* the claim — the generated tree
intentionally has no mutable ownership column.

**What about the 6 oversize atomic groups?**
They're blocked. A cycle or partial-type group that can't fit inside the size caps needs an
explicit team decision on how to decompose it before anyone touches it — don't split it
silently and don't execute the listed slices independently.

**Why can't I just start with `Expert.Interfaces`?**
Because hundreds of already-enabled files depend on it. Converting a file near the bottom of
the layering stack lights up warnings across the whole solution at once. That's exactly the
expensive direction — top-down means highest branches (nothing depends on them) first, then
peel downward.

**Do I need to run the Swagger regeneration step?**
Only if your slice touches `Expert.WebApi`, `Expert.Website2`, API models/routes, or any
serialized public model where nullability could change the generated OpenAPI contract. See
Step 6.3 of [`nullable-conversion-prompt.md`](./nullable-conversion-prompt.md) for the exact
commands and what counts as an acceptable diff.
