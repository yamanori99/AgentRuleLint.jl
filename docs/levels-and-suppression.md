# Rule levels and suppression

This page is for people configuring and running AgentRuleLint.jl in a
project. Rule behaviour beyond levels lives in `agentrulelint explain
<rule-id>`.

## Rule levels

Each rule is configured with one level. The closed set is:

<!-- agentrulelint-doc-levels -->
forbid
deny
warn
allow
<!-- /agentrulelint-doc-levels -->

`allow` turns a rule off where the rule permits it.

`deny` reports a violation. A valid `# agentrulelint-expect:` comment on the
anchor line can suppress it.

`warn` is not advisory. It participates in exit status the same way as `deny`
and `forbid` at the default threshold.

`forbid` always fails an unsuppressed hit and cannot be waived with an expect
comment on a forbid-level rule.

The default exit threshold is `warn`. Any unsuppressed finding whose level is
at or above the threshold makes `check` exit 1. You can raise the threshold for
one run with `--exit-severity deny` or `--exit-severity forbid`, or set
`exit_severity` in `.AgentRuleLint.jl.toml`.

Findings at level `forbid` always count toward exit, even when the configured
threshold is lower.

## Dispositions

Each finding also has a disposition: `must-fix`, `needs-human-approval`, or
`information`. Disposition is separate from level. It tells you what kind of
action the output describes, not how loud the rule is.

Most findings are `must-fix`. Some rules emit `needs-human-approval` when a
change may be acceptable after a human review (for example protected-path
edits). `information` is reserved for context-only findings.

## `--approval-by-review`

This CLI-only flag splits exit behaviour from review findings. With
`--approval-by-review`, `needs-human-approval` findings are still listed, but
they do not change the exit code. `must-fix` findings behave as without the
flag. The flag is not a config key.

Use the flag only when all of the following hold. Otherwise treat every
finding as `must-fix`.

1. CODEOWNERS covers the protected paths (for example `.github/**`,
   `.AgentRuleLint.jl.toml`, `.agents/**`).
2. Branch protection requires approval from those code owners before merge.
3. Agents run under credentials that cannot approve their own pull request.

When agents act with the owner's account, the flag changes only how findings
are presented. A pull request that edits protected paths, including CI
workflows and the linter config, can then pass with those findings listed
under needs human approval. The owner's review is the only check on them.

## Suppression comments

Syntax:

```julia
# agentrulelint-expect: <rule-id> reason="..."
```

The marker must be a standalone `#` comment line (ASCII). The `reason` must be
non-empty. It attaches to the first non-blank code line after contiguous expect
lines on the same anchor.

Expect markers in string literals, character literals, commands, and docstrings
do not count. Invalid or misplaced expects are reported by `expect-audit`.

An expect suppresses only violations whose anchor line matches that line.
Expects are not allowed above `catch`, inside `# runic: off` regions, inside
multiline call arguments, or separated from the anchor by a blank line. Those
placements do not suppress anything.

You cannot use an expect to suppress a finding from a rule configured at
`forbid`.

Run `agentrulelint explain expect-audit` for the full placement rules.
