# nullable-enable

## Objective

Convert one `#nullable disable` slice of WebCore to nullable-aware code and open a **draft** PR
from `origin/dev`, following the full playbook.

## Usage

- `/nullable-enable` — agent shows the plan and asks which slice
- `/nullable-enable NUL-expert-library-payment-<hash>` — start from a specific plan PR id
- `/nullable-enable Expert.Tests/UnitTests` — take the first unblocked slice of an area
- `/nullable-enable wi 40143` — use an existing PBI

## Action

Read and follow **`docs/plans/nullable/nullable-conversion-prompt.md`** from the first line.

- You start in the "Nullable Enable" project root; the WebCore checkout is `WebCore/`.
- Do not convert anything until the prompt's Step 1 STOP is satisfied (developer chose a slice,
  or the invocation already named one — then confirm it against open PBIs and continue).
- Plan and priorities: `docs/plans/nullable/nullable-conversion-tree.md` (generated, read-only).
- Human background, if asked: `docs/plans/nullable/nullable-developer-guide.md`.
