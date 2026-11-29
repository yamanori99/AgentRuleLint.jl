# Review findings and `--approval-by-review`

Some changes are legitimate only after a human reviewer approves them. The
linter classifies each finding by **disposition**:

| Disposition | Meaning |
| ----------- | ------- |
| `must-fix` | Correctness or policy violation; the change must be fixed or reverted. |
| `needs-human-approval` | The diff may be acceptable if an authorized reviewer approves it. |
| `information` | Context only; reserved for future use. |

In step 1, only `protected-paths` emits `needs-human-approval`. Every integrity
finding (including `analysis-incomplete`) stays `must-fix` and cannot be
reclassified.

## `--approval-by-review` (CLI only)

```
agentrulelint check --approval-by-review [other options]
```

The flag exists **only on the CLI**. It is not a config key; a PR cannot enable
it through `.AgentRuleLint.jl.toml`.

**Without the flag:** behaviour matches the previous release byte for byte
(goldens). `protected-paths` findings fail the check like any other `forbid`
finding.

**With the flag:** `needs-human-approval` findings appear in a separate section
in `human` and `agent` output and carry optional `disposition` in JSON. They do
**not** affect the exit code. `must-fix` findings behave as without the flag.
`sarif` / `github` formats are unchanged.

Malformed uses such as `--approval-by-review=false` exit **2**.

## When the option is safe to use

Use `--approval-by-review` only when **all** of the following hold:

1. **CODEOWNERS** covers protected paths (for example `.github/**`,
   `.AgentRuleLint.jl.toml`, `.agents/**`, `schemas/**`).
2. **Branch protection** requires approval from those code owners before merge.
3. **Agents and approvers differ:** automation runs under credentials that cannot
   satisfy the required review on its own PR (same-account PRs cannot approve
   themselves).

Without these, do not pass the flag. Treat every finding as `must-fix`.

## Intended CI shape (not implemented in step 1)

- The dogfood job runs `agentrulelint check --diff … --config-from …
  --approval-by-review` so merge is blocked only on new `must-fix` findings.
- A separate informational step prints the `needs human approval` section for
  reviewers (no merge gate on that step alone).

Authorization stays with the platform (CODEOWNERS + branch protection), not with
files or signatures in the PR tree.

## Future candidates (not reclassified in step 1)

| Candidate | Why it might become `needs-human-approval` | Recommendation |
| --------- | ------------------------------------------ | -------------- |
| New `agentrulelint-expect` suppressions | Waives a rule at a site; similar to owner waiver | Keep `must-fix` until expect policy is explicit in #110 output (`may` / human ask). |
| `ceiling-ratchet` / raised ceilings | Lowers counted bar | Stay `must-fix` (integrity). |
| `scope-paths` allow-list entries | Bypasses scope enforcement | Stay `must-fix`. |
| Dependabot-only manifest churn | Often intentional dep updates | Stay `must-fix`; use platform review, not disposition. |

Step 1 defers these; only `protected-paths` uses `needs-human-approval`.
