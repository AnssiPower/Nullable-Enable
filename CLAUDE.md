# Nullable Enable

Working folder for the WebCore `#nullable disable` migration. The WebCore repository is the
`WebCore/` subfolder (its own git repo, branch `dev`); everything else here is migration tooling.

## Layout

```
WebCore/                     WebCore checkout under migration (separate git repo)
WebCore-nullable-*/          agent worktrees, one per slice (disposable)
scripts/nullable_plan.py     scans WebCore/, generates the plan; --check (freshness) and
                             --require-zero (end-state) gates
scripts/nullable-warning-gate.ps1    Capture/Compare all compiler diagnostics (-RepoRoot <checkout>)
scripts/tests/               unit tests for the two Python tools
docs/plans/nullable/nullable-conversion-tree.md     generated plan - never hand-edit
docs/plans/nullable/nullable-conversion-prompt.md   agent playbook for one slice PR
docs/plans/nullable/nullable-developer-guide.md     human guide - start here
```

## Rules

- Start the conversion process with `/nullable-enable`.
- Run `python scripts/...` commands from this folder, git commands inside `WebCore/` or a worktree.
- The generated tree is read-only input; regenerate with `python scripts/nullable_plan.py` after
  merges instead of editing it.
- `NULLABLE_WEBCORE_ROOT` env var points the Python tools at a worktree instead of `WebCore/`.
- Never touch developer changes in `WebCore/`; slice work happens in a fresh worktree per the prompt.
- WebCore's own rules apply to all code changes: `WebCore/AGENTS.md`, `WebCore/.cursor/rules/*.mdc`.
