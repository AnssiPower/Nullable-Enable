# Nullable Enable

Working folder for the WebCore `#nullable disable` migration. The WebCore repository itself is
checked out as the `WebCore/` subfolder (its own git repo, branch `dev`); everything else in this
folder is migration tooling and planning.

## Layout

```
WebCore/                     WebCore checkout under migration (separate git repo, not part of this repo)
WebCore-nullable-*/          agent worktrees, one per slice (disposable)
scripts/nullable_plan.py     scans WebCore/, generates the plan; --check (freshness) and
                             --require-zero (end-state) gates
scripts/nullable-warning-gate.ps1    capture/compare all compiler diagnostics (-RepoRoot <checkout>)
scripts/tests/               unit tests for the two Python tools
docs/plans/nullable/nullable-conversion-tree.md     generated plan - never hand-edit
docs/plans/nullable/nullable-conversion-prompt.md   agent playbook for one slice PR
docs/plans/nullable/nullable-developer-guide.md     human guide - start here
```

## Usage

- Start the conversion process with the `/nullable-enable` command in Claude Code.
- Run `python scripts/...` commands from this folder; run git commands inside `WebCore/` or a worktree.
- The generated conversion tree is read-only input; regenerate it with
  `python scripts/nullable_plan.py` after merges instead of editing it by hand.
- Set the `NULLABLE_WEBCORE_ROOT` env var to point the Python tools at a worktree instead of `WebCore/`.
- Never touch developer changes in `WebCore/`; slice work happens in a fresh worktree per the prompt.
- WebCore's own rules apply to all code changes: `WebCore/AGENTS.md` and `WebCore/.cursor/rules/*.mdc`.

Read `docs/plans/nullable/nullable-developer-guide.md` for the full workflow.
