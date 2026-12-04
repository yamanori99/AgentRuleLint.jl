# AgentRuleLint.jl NEWS

From 0.1.0 on, this file lists the changes since the previous release, and **[CI-breaking]** marks a change that can turn a passing CI red compared with the previous release.

## Unreleased

## 0.1.0-rc1

First release candidate for 0.1.0.

### Highlights

- **Fail-closed check.** `agentrulelint check` fails when it cannot analyse something instead of passing. It exits 0 when nothing at or above the threshold is found, 1 when something is, 2 when the command, the configuration, git, or a source file cannot be processed, and 3 for an internal error ([Run](https://yamanori99.github.io/AgentRuleLint.jl/dev/getting-started/#Run)).
- **Built-in rules, levels, and presets.** Built-in rules cover weakened tests, protected files, silent error handling, suppression comments, and manifest sync, and opt-in presets add more. Each rule has a level (`forbid`, `deny`, `warn`, `allow`), and `agentrulelint explain <rule-id>` prints what it checks and why ([Rules](https://yamanori99.github.io/AgentRuleLint.jl/dev/rules/), [Rule levels](https://yamanori99.github.io/AgentRuleLint.jl/dev/levels-and-suppression/)).
- **`check --diff` for pull requests.** `check --diff <ref>` lints only the changes since the ref and reads the rules from that ref, so a change cannot relax the rules that judge it ([CI with GitHub Actions](https://yamanori99.github.io/AgentRuleLint.jl/dev/ci/)).
- **Protected paths and `--approval-by-review`.** Under `--diff`, changes to the linter config, lock files, `Project.toml`, and paths you list under `[rules.protected-paths]` are reported for human approval. With `--approval-by-review`, those findings are listed without failing the run, for repositories where code owners must approve ([`--approval-by-review`](https://yamanori99.github.io/AgentRuleLint.jl/dev/levels-and-suppression/#approval-by-review)).
- **Adoption with ceilings.** `agentrulelint ratchet --write` records per-file finding counts, and plain `check` then passes while each count stays at or below its ceiling. `check --diff` still reports new findings on changed lines ([Existing findings](https://yamanori99.github.io/AgentRuleLint.jl/dev/getting-started/#Existing-findings)).
- **Config file.** `agentrulelint init` writes `.AgentRuleLint.jl.toml`, which is itself protected. Optional `[files] exclude` globs leave paths out of the default file set ([Create a config](https://yamanori99.github.io/AgentRuleLint.jl/dev/getting-started/#Create-a-config)).
- **Worktree symlinks are reported, not followed.** The `worktree-symlink` rule reports symlinks for owner review, and their targets are never read or linted ([`worktree-symlink`](https://yamanori99.github.io/AgentRuleLint.jl/dev/rules/#worktree-symlink)).
- **Human and JSON output.** Human output is the default. `--format json` writes JSONL whose shape is pinned by the published schemas under `schemas/` ([Public schema contract](https://yamanori99.github.io/AgentRuleLint.jl/dev/schema-contract/)).
- **Run logs.** An optional `[run_log]` table writes one JSONL file per `check` run to a directory in the repository ([Run logs](https://yamanori99.github.io/AgentRuleLint.jl/dev/getting-started/#Run-logs)).
- **Documentation site.** Setup, rule levels, CI, and generated rule and command-line references are on the [documentation site](https://yamanori99.github.io/AgentRuleLint.jl/dev/).

### Known limitations

- Windows is not supported: repository inspection exits 2 on Windows ([#99](https://github.com/yamanori99/AgentRuleLint.jl/issues/99)).
- For a --config path outside the repository, the symlink check skips known platform symlinks by name ([#346](https://github.com/yamanori99/AgentRuleLint.jl/issues/346)).
