# Review findings and `--approval-by-review`

Some changes are legitimate only after a human reviewer approves them. The
linter classifies each finding by **disposition**:

| Disposition | Meaning |
| ----------- | ------- |
| `must-fix` | Correctness or policy violation; the change must be fixed or reverted. |
| `needs-human-approval` | The diff may be acceptable if an authorized reviewer approves it. |
| `information` | Context only; reserved for future use. |

In step 1, `protected-paths` and the `test-integrity` assertion-count ratchet
(`@test/@test_throws assertion count decreased`) emit `needs-human-approval`.
Every other integrity finding (including `analysis-incomplete`) stays
`must-fix` and cannot be reclassified.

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

### Required dogfood (dogfood is a required status check)

Use `--approval-by-review` only when **all** of the following hold:

1. **CODEOWNERS** covers protected paths (for example `.github/**`,
   `.AgentRuleLint.jl.toml`, `.agents/**`, `schemas/**`).
2. **Branch protection** requires approval from those code owners before merge.
3. **Agents and approvers differ:** automation runs under credentials that cannot
   satisfy the required review on its own PR (same-account PRs cannot approve
   themselves).

Without these, treat every finding as `must-fix`.

### Single account, dogfood not required (common case)

When agents act with the owner's account and dogfood is informational or
optional, `--approval-by-review` changes **only how findings are presented**, not
platform enforcement. The real gate is the owner's merge decision. Agents must not
merge (see agent instructions); the owner reads the **needs human approval**
section in dogfood output before merging.

This setup does **not** protect against agent merges of protected-path edits: with
the option on, a PR that touches protected paths—including CI workflows,
`scripts/dogfood.sh`, or linter config—can pass dogfood (exit 0) with those hits
listed only under needs human approval. The owner's review is then the only check
on that material.

## Intended CI shape

- The dogfood step sets `DOGFOOD_APPROVAL_BY_REVIEW: "1"` so every check receives
  `--approval-by-review`.
- The needs human approval section is printed in the job log and retained in the
  uploaded `human.log`.

Authorization for the strict case stays with the platform (CODEOWNERS + branch
protection), not with files or signatures in the PR tree.

## Future candidates (not reclassified in step 1)

| Candidate | Why it might become `needs-human-approval` | Recommendation |
| --------- | ------------------------------------------ | -------------- |
| New `agentrulelint-expect` suppressions | Waives a rule at a site; similar to owner waiver | Keep `must-fix` until expect policy is explicit in #110 output (`may` / human ask). |
| `ceiling-ratchet` / raised ceilings | Lowers counted bar | Stay `must-fix` (integrity). |
| `scope-paths` allow-list entries | Bypasses scope enforcement | Stay `must-fix`. |
| Dependabot-only manifest churn | Often intentional dep updates | Stay `must-fix`; use platform review, not disposition. |

Step 1 defers these; `protected-paths` and the test-integrity assertion-count
ratchet use `needs-human-approval`.
