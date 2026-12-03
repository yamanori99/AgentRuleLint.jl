# AgentRuleLint.jl NEWS

CI-breaking changes are marked **[CI-breaking]**. Tracked from [#65](https://github.com/yamanori99/AgentRuleLint.jl/issues/65).

## Unreleased (0.1.0-DEV)

### Plain `check` does not follow worktree symlinks ([#339](https://github.com/yamanori99/AgentRuleLint.jl/issues/339))

**[CI-breaking]** Plain `check` no longer dereferences tracked symlinks. The built-in
`worktree-symlink` rule (default `deny`, disposition `needs-human-approval`) reports them
instead of linting outside the repository or aborting on dangling links, directory
symlinks, or loops. Symlinks whose target is another lint path are skipped (the target
is linted on its own). Use `--approval-by-review` to list symlink findings without
failing the run.

### Ceilings accept existing findings by count ([#293](https://github.com/yamanori99/AgentRuleLint.jl/issues/293))

**[CI-breaking]** After `ratchet --write`, plain `check` exits 0 while each
recorded per-(rule, path) violation count stays at or below its ceiling. Covered
findings use disposition `accepted-by-ceiling` and appear in human output under
**Accepted by ceilings** (with counts). An increase still fails (`ceiling-ratchet`);
a decrease is reported until `ratchet --write` lowers the ceiling. `forbid`-level
rule findings are never accepted. `check --diff` is unchanged: new findings on
changed lines fail regardless of ceilings.

### Config: `[files] exclude` for default scans ([#344](https://github.com/yamanori99/AgentRuleLint.jl/pull/344))

**[CI-breaking]** Optional top-level `[files] exclude` replaces the removed
`[dogfood] exclude_globs`. Globs apply only when `check` discovers files (no
explicit `paths` argument). `check --diff` uses `files.exclude` from the config
at the diff base ref via `--config-from`.

### `--diff` reports changed symlinks for review ([#305](https://github.com/yamanori99/AgentRuleLint.jl/issues/305))

**[CI-breaking]** Under `--diff`, symlink paths in the diff are no longer dereferenced.
The built-in `worktree-symlink` rule (default `deny`, disposition `needs-human-approval`)
reports them instead. Use `--approval-by-review` to list them without failing the run.

### Reject symlink config and ceilings paths ([#338](https://github.com/yamanori99/AgentRuleLint.jl/issues/338))

**[CI-breaking]** `.AgentRuleLint.jl.toml` and `.agentrulelint/ceilings.toml`
must be regular files in the worktree. A symlink at either path is a `ConfigError`
(exit 2). This closes a fail-open where a committed symlink could load policy
from outside the repository without a git diff. Git blob reads at a ref are
unchanged.

### Constant folder: char literals, `String([...])` hex bytes, and real JuliaSyntax kinds ([#307](https://github.com/yamanori99/AgentRuleLint.jl/issues/307))

Syntax walks now compare `kind(node)` to `JuliaSyntax.K"..."` constants instead of
bogus `string(kind)` names such as `"inertparen"` or `"''"`. The constant folder folds
char literals in `*` / `string(...)`, unwraps nested `parens`, parses underscored
hex literals, and only folds `String` arguments that are byte vector literals or
`UInt8[...]` constructors (not indexing `ref`s). Unsupported elements fail closed
with `nothing` without throwing. Split forbidden literals like `"MAR" * 'K'` are reported.

Comparisons in `try_catch_analysis` that never matched before now use real kinds, so
`silent-catch` may report differently on user code; this repository's check findings
did not change.

### Ceilings exclude forbid-level rules ([#292](https://github.com/yamanori99/AgentRuleLint.jl/issues/292))

**[CI-breaking]** `ratchet --write` no longer writes `[violations]` or `[expects]`
entries for rules whose effective level is `forbid`. A hand-written ceilings
entry for a forbid rule is a `ConfigError` (exit 2): forbid findings cannot be
accepted by ceilings. `deny` and `warn` ceilings are unchanged.

### Config: presets as frozen rule level sets ([#283](https://github.com/yamanori99/AgentRuleLint.jl/issues/283))

Built-in presets (`shell-safety`, `moved-definition`, `unsafe-boundary/strict`) are
defined once in `src/presets.jl` as fixed `(rule id => level)` sets derived from each
rule's `RuleDef`. Enabling a preset turns on its rules at those levels; an optional
`[rules.<id>]` table still overrides `level`. Preset contents are pinned in
`test/goldens/presets/levels.txt` (change only with a minor version bump).

### manifest-sync: sort project `[sources]` by package name only ([#318](https://github.com/yamanori99/AgentRuleLint.jl/issues/318))

Julia 1.13 compares both elements of `Pair` during `sort` on `collect(sources)`;
`Dict` source tables are not ordered and previously crashed `check` (exit 3).
`manifest-sync` now sorts source entries with `by = first` (package name).

### Config rule table `level` defaults ([#283](https://github.com/yamanori99/AgentRuleLint.jl/issues/283))

**[CI-breaking]** Omitting `level` in a `[rules.<id>]` table now uses each rule's
`RuleDef` default instead of always defaulting to `deny`. For example,
`[rules.silent-catch]` without `level` resolves to `warn`.

**[CI-breaking]** `expect-audit` stays enabled when its table is omitted; its
effective level remains `forbid`. Setting `rules.expect-audit.level` below
`forbid` is a `ConfigError` (exit 2).

**[CI-breaking]** A `[rules.<id>]` table without `level` is a `ConfigError` when
the rule's `RuleDef` default is `allow` (today: `test-integrity-skip-reason`), or
for `[rules.test-integrity]` (built-in detection levels vary by row). Set
`rules.<id>.level` explicitly.

**[CI-breaking]** Built-in `rules.<id>` tables must not set `intent` or `do_not`
(text comes from `RuleDef` only). Use `agentrulelint explain <rule-id>`. Project
rules (`[[project_rules]]`) may still set `intent` and `do_not`.

### test-integrity: `--diff` runtests removal fail-open gaps ([#271](https://github.com/yamanori99/AgentRuleLint.jl/issues/271), [#272](https://github.com/yamanori99/AgentRuleLint.jl/issues/272))

Whole-file `test-integrity` findings (including `test/runtests.jl` entry removals) are no longer
dropped when the anchor line is off the changed-line set. Non-literal top-level `include` and
`@testset` driver entries are compared by normalized source text so their removal is reported
in `--diff` mode.

### Rule text lock and classification ([#110](https://github.com/yamanori99/AgentRuleLint.jl/issues/110), [#59](https://github.com/yamanori99/AgentRuleLint.jl/issues/59))

**[CI-breaking]** Built-in `RuleDef` `fix` / `do_not` / `intent` strings and `silent-catch`
violation messages are rewritten (category-style `do_not`, integrity-rule `fix` text,
`unsafe-boundary/strict` intent). JSON diagnostics add `classification` (`exact`,
`heuristic`, `per-row`) from `RuleClassification` on built-in rules. `agentrulelint explain`
prints `classification` (and `silent-catch` `title`).

Fingerprint v1 includes normalized message text in its payload (part of finding identity
from 0.1.0 on). Shortening `silent-catch` messages changes fingerprints for those findings.

### Align built-in default rules with `agentrulelint init` ([#59](https://github.com/yamanori99/AgentRuleLint.jl/issues/59))

**[CI-breaking]** With no `.AgentRuleLint.jl.toml`, `check` now enables `test-integrity`
at the same level as an explicit `[rules.test-integrity]` table (vacuous assertions,
`test/runtests.jl` include removals, and related findings). Projects that relied on
missing config to skip test integrity must add `level = "allow"` or fix the tests.
`agentrulelint init` now writes every built-in rule that is on by default, including
`expect-audit`, `silent-catch`, `manifest-sync`, and `test-integrity`, at each rule's
built-in default level (unchanged opt-in rules and `scope-paths` with `--allow-paths`).

### **[CI-breaking]** test-integrity: assertion-count ratchet in diff mode ([#180](https://github.com/yamanori99/AgentRuleLint.jl/issues/180))

`check --diff` compares `@test` and `@test_throws` counts across all test files
reachable from `test/runtests.jl` via literal `include`s (driver reachability from
#202 plus nested literal includes). Vacuous `@test` conditions are excluded
(same rules as the forbid trivial-true row). When the head total is below base,
one `deny` finding lists base and head totals and per-file drops; disposition is
`needs-human-approval` (see `docs/review-findings.md`). Unreachable suite
graphs fail closed via `analysis-incomplete`. No effect without `--diff`.

### `check` boolean keywords ([#223](https://github.com/yamanori99/AgentRuleLint.jl/issues/223))

Non-`Bool` `approval_by_review` and `worktree_config` values now exit **2** with
`ConfigError` instead of crashing with an internal error. `true` / `false` behaviour
is unchanged.

### JSON diagnostics require `disposition` ([#261](https://github.com/yamanori99/AgentRuleLint.jl/issues/261))

**[CI-breaking]** Every `diagnostic` record in `check --format json` now includes
`disposition` (`must-fix`, `needs-human-approval`, or `information`). The JSONL
schema marks the field required. Previously, default runs omitted it; only
`--approval-by-review` JSON included it, so validators or scripts that assumed
the key was absent on ordinary output must accept it always.

### One file set for plain `check` and `--diff` ([#158](https://github.com/yamanori99/AgentRuleLint.jl/issues/158))

**[CI-breaking]** Plain `check` no longer lints ignored files; only tracked paths (including
tracked paths that match `.gitignore`) and untracked, not-ignored paths are checked. A path
listed only in `.gitignore` is not checked locally; CI checks committed (tracked) files, which
are linted even when they match `.gitignore`. Git is required for repository-wide checks (fail
closed, exit 2, no directory walk). Local `check --diff` now includes untracked, not-ignored
files as added. Human and JSON output report tracked and untracked file counts on the
provenance line and in the JSON `summary` record (`null` when path-scoped checks cannot classify
tracked vs untracked).
### Drop `agent` output format ([#110](https://github.com/yamanori99/AgentRuleLint.jl/issues/110))

**[CI-breaking]** `--format agent` and `default_format = "agent"` are removed. They exit 2
with a `ConfigError` naming `human` and `json` (no silent fallback). Coding agents read
`human`; programs use `json`. The `check_agent.txt` goldens and `format_agent` are gone.

### Human output: escape control characters in displayed text ([#110](https://github.com/yamanori99/AgentRuleLint.jl/issues/110))

Paths, excerpts, diff lines, and rule messages in `human` now replace C0/C1 controls, DEL,
LS/PS, LRM/RLM/ALM, and bidi controls with visible escapes (`\n`, `\t`, `\e`, `\x7f`,
`\u202e`, …). Printable Unicode is unchanged; tab is always shown as `\t`. Inline excerpt
truncation keeps a closing backtick.

### Human output: location display cap skips needs-approval findings ([#110](https://github.com/yamanori99/AgentRuleLint.jl/issues/110))

The 200-location human display cap applies only to `must-fix` and `information`
findings. The `needs-human-approval` section is always printed in full; the
omitted-count line counts only capped dispositions.

### **[CI-breaking]** Syntax name resolution for qualified macros, `var"…"`, and quoted properties ([#125](https://github.com/yamanori99/AgentRuleLint.jl/issues/125) Part B items 1–4)

Rules that match macro and call names now resolve qualified `Base.@…` forms, `var"…"` callees,
`Core.:sym` property calls, and `@var"…"` macros from the JuliaSyntax tree instead of source
slices. Projects using these spellings to evade `unsafe-boundary`, `test-integrity`, or
`silent-catch` will see new findings. Unresolved name shapes fail closed with `InternalError`.

### `silent-catch`: capture-then-`@test` in `test/` ([#28](https://github.com/yamanori99/AgentRuleLint.jl/issues/28))

Findings no longer fire under `test/` for capture-then-assert patterns: assign `err = nothing`
then `try` / `catch` with `err = e`, or `err = try ... catch e; e end`, followed in the same
block by a direct `@test` on `err` (or `return @test ...`) before any reassignment. Other paths
are unchanged.

### Opt-in preset `agent-instructions` ([#28](https://github.com/yamanori99/AgentRuleLint.jl/issues/28))

Enable with `presets = ["agent-instructions"]` to extend `protected-paths` with agent
instruction files at any depth (`**/AGENTS.md`, `**/.agents/**`, `**/.cursor/**`, and
related globs; `.github/copilot-instructions.md` remains repo-root only). Not
auto-protected; `agentrulelint init` includes the preset in its template.
Compatible config-schema bump (new preset enum value).

### test-integrity: more trivially true `@test` conditions ([#37](https://github.com/yamanori99/AgentRuleLint.jl/issues/37))

The forbid-level trivial-true row now covers `isa` / `<:` to `Any`, folded `!false` /
`!!true`, literal comparisons, and same-expression `===` without calls. A new
heuristic row (candidate default `off`) flags structural `==`, `isequal(x, x)`, and
`≈` self-comparisons because they are not trivial for `NaN` or `missing`.

### Public API: no exports; `SourceError` replaces `ParseError` ([#52](https://github.com/yamanori99/AgentRuleLint.jl/issues/52))

**[CI-breaking]** Library callers must qualify supported names (`AgentRuleLint.check`, …);
`using AgentRuleLint` no longer brings API symbols into scope. Exports are removed; the
supported surface is marked with Julia `public` instead. `ParseError` is renamed to
`SourceError` (no alias) to reflect non-parse failures and avoid clashing with
`JuliaSyntax.ParseError`. CLI exit codes and user-facing messages are unchanged.

### Review finding dispositions and `--approval-by-review` ([#70](https://github.com/yamanori99/AgentRuleLint.jl/issues/70) step 1)

Findings carry an internal `FindingDisposition` (`must-fix`, `needs-human-approval`,
`information`). `protected-paths` sets `needs-human-approval`; integrity findings
stay `must-fix`. CLI-only `--approval-by-review` lists review findings separately
and excludes them from the exit code. Without the flag, output and exit behaviour
are unchanged. JSON adds optional `disposition` on diagnostics when the flag is
set (compatible schema bump). See `docs/review-findings.md`.

### expect-audit: comment-only marker scan ([#217](https://github.com/yamanori99/AgentRuleLint.jl/issues/217))

`expect-audit` no longer treats `agentrulelint-expect` markers inside string, command, or
character literals as real expects. Parsed Julia sources use JuliaSyntax `Comment` trivia only;
unparseable `.jl` files keep the conservative text scan. Findings may disappear only where they
were false positives (not CI-breaking).

### Dogfood `DOGFOOD_ROOT` ([#230](https://github.com/yamanori99/AgentRuleLint.jl/issues/230) part 1)

`scripts/dogfood.sh` honours `DOGFOOD_ROOT` as the repository root to check (and the
git worktree source) when set to an absolute path to an existing git work tree; unset
leaves behaviour and output byte-identical to before. Invalid values exit **2** before
checks. `meta.json` and stderr record the resolved root when `DOGFOOD_ROOT` is set.
Linter worktrees and artifact output stay outside the checked tree (`mktemp -d` or
caller-supplied paths).

### Dogfood `DOGFOOD_APPROVAL_BY_REVIEW` ([#70](https://github.com/yamanori99/AgentRuleLint.jl/issues/70) step 2)

`scripts/dogfood.sh` honours `DOGFOOD_APPROVAL_BY_REVIEW=1` by passing
`--approval-by-review` to every check invocation; unset or empty leaves behaviour
unchanged. `meta.json` records `approval_by_review`. Invalid values exit **2**
before checks run. See `docs/review-findings.md` for single-account vs required
dogfood deployments.

### One cause, one violation **[CI-breaking]** ([#110](https://github.com/yamanori99/AgentRuleLint.jl/issues/110))

`expect-audit` no longer reports both placement/anchor findings and a redundant
`unused expect` for the same expect line, and drops lower-priority placement-family
messages when a more specific one already applies (e.g. multiline call over not
anchored on the same comment). Project rules dedupe nested constant-fold spans so one
folded forbidden literal yields one diagnostic (wider span kept).
Violation counts and fingerprints drop for affected corpora; ceiling files may need
updating before the 0.1.0 tag.

### Windows: fail closed for repository inspection (**[CI-breaking]**)

On Windows, `check`, `init`, `ratchet --write`, and `report` now exit **2** with
an explicit unsupported-platform error instead of silently matching nothing on
backslash paths. `explain`, `--help`, and `--version` still work. Full Windows
support is tracked in [#99](https://github.com/yamanori99/AgentRuleLint.jl/issues/99).
The host signal is `Sys.iswindows()` only (no task-local or other runtime override).

### test-integrity-skip-reason: opt-in syntax for skip/broken reasons (#35 step 1)

Built-in rule `test-integrity-skip-reason` (default `allow`) requires machine-checkable
reasons on `@test_skip`, `@test_broken`, and keyword `skip=` / `broken=` `@test` forms.
See `docs/test-integrity-skip-reasons.md`. Default-off until a later ratchet; diff
skip/broken counts are unchanged. Out of scope: open-issue checks and removed-assertion
commit trailers.

### UTF-8: `slice_line_codepoint_cols` end column

Spans whose end column falls on a multi-byte codepoint no longer raise
`StringIndexError` when building anchor text or excerpts. Fingerprint v1 is
unchanged for anchors that already succeeded; violations that previously failed
during fingerprint assignment now receive stable `v1:` fingerprints
([#210](https://github.com/yamanori99/AgentRuleLint.jl/issues/210)).

### Target parse syntax version from `[compat] julia` ([#57](https://github.com/yamanori99/AgentRuleLint.jl/issues/57))

`check` parses Julia sources at the lowest `MAJOR.MINOR` admitted by the target
repository root `Project.toml` `[compat] julia` (minimal parser aligned with Pkg compat
forms; see `test_compat_julia_lower_bound_parity.jl`). Missing
`Project.toml` or a `julia` entry uses the running Julia version. `--syntax-version MAJOR.MINOR`
overrides. JSON headers add optional `syntax_version_source` (`compat`, `running`, or
`cli`). Under `--diff`, compat is read from the working tree (changing `[compat] julia`
changes the parse version). Subpackage `Project.toml` files are out of scope.

### Malformed target `Project.toml` `[compat]` fails closed ([#214](https://github.com/yamanori99/AgentRuleLint.jl/issues/214))

A root `Project.toml` that is not valid TOML, a `compat` entry that is not a table, or a
`julia` compat entry that is not a string now raises `ConfigError` (exit 2) naming the file.
Missing `Project.toml` and a `[compat]` table without `julia` still fall back to the
running Julia version (`syntax_version_source` = `running`).

### Preset `moved-definition` (opt-in, `--diff`)

Enable with `presets = ["moved-definition"]`. Under `--diff`, reports `function`,
`const`, and `macro` definitions removed on the base side that reappear on the head
side with the same alpha-renamed syntax tree when the name or path differs. Default
level is `warn` when only the preset is set.

Whole-file git renames (`R` with `old_path` → `path`) no longer report definitions
that are unchanged on both sides of the pair (same binding name and fingerprint).
Git copy events (`C`) are unchanged. Rename records without `old_path` skip
pair matching (fail-closed).

```toml
presets = ["moved-definition"]
```

### **[CI-breaking]** test-integrity: per-detection default levels

Built-in `test-integrity` findings now use row-specific default levels
(`test_integrity_builtin_level` in `test_integrity.jl`, mirrored in
`docs/test-integrity-classification.md`):

- `forbid`: trivial `@test` fold; `exit(...)` in the driver; deleted
  `test/runtests.jl` in diff.
- `deny`: `@test_skip` / `@test_broken` count increase; runtests
  `include` / `@testset` removal; deleted test file still referenced from base
  runtests.
- `off`: broad `@test_throws`; `isapprox`/`≈` tolerance loosened (no config
  opt-in before 0.1.0).

Config that omits `[rules.test-integrity]` still enables the rule at `deny`.
`forbid` rows stay `forbid` for every configured rule level, including `allow`.
Rule `level = "allow"` or `warn` only affects deny rows. `analysis-incomplete`
for fold budget stays `forbid`.

### test-integrity: head-reachable diff matching for driver refactors

Diff mode no longer reports `removed from test/runtests.jl` when head still
reaches the same tests via a git rename, a covered file split, a literal
`include` moved inside a `@testset`, or a driver `@testset` moved into an
included file. Driver reachability counts only top-level and `@testset`-nested
literal `include` paths (not dead code). Split and rename covers require head
files to retain every base `@testset` title and per-macro Test assertion counts
at least as high as base. Deleting a test file **and** removing its driver
`include` in the same diff still reports an **intended** `deleted test file …
(include removed in same diff)` finding so reviewers see deliberate shrink.

### Schema contract SemVer gate (test-only)

`Pkg.test` compares `schemas/` and fingerprint generation at the last `v*` release
tag with `HEAD` and fails when `Project.toml` is not bumped enough for compatible
or breaking schema diffs ([#111](https://github.com/yamanori99/AgentRuleLint.jl/issues/111)).
Before the first release tag, the check prints `skipped: no release tag`. Contract
details: `docs/schema-contract.md`.

### JSON header: `syntax_version` and correct `parser` identity

`check --format=json` and `agentrulelint report` header records include `syntax_version`
(`MAJOR.MINOR` passed to JuliaSyntax `parseall` for the run). The `parser` field now reports
loaded JuliaSyntax (`JuliaSyntax@<version>+<git-tree-sha1 prefix>`) instead of the running
Julia version.

### `protected-paths` diff excerpts anchor on changed lines

With `--diff`, each `protected-paths` finding on a head-side file now spans
the first changed new-side line and appends a deterministic `changed lines`
summary from the unified diff (`-U0`), including a capped `removed:` excerpt
when lines were deleted. Fingerprints for `protected-paths` change; other
rules are unchanged.

### **[CI-breaking]** `--allow-paths` rejects empty comma-separated items

A comma-separated `--allow-paths` value with an empty item (doubled comma, leading or
trailing comma, or only spaces between commas) is `ConfigError` (exit 2) naming the
1-based position. Empty items were previously dropped silently.

### **[CI-breaking]** unknown `[rules.<id>]` is `ConfigError`

Each `[rules.<id>]` (including nested `[rules]` keys) must name a built-in or preset
rule table id from `RULE_DEFS_BY_ID`. Unknown or misspelled ids fail closed (exit 2),
with an optional `did you mean "<id>"?` hint when within edit distance 2.

### **[CI-breaking]** `agentrulelint_version` pin is `"MAJOR.MINOR"`

The config pin must be `"MAJOR.MINOR"` (for example `"0.1"`), meaning any patch release
in that minor series. The old `"=X.Y.Z"` spelling is rejected with a message naming the
accepted form. Other forms (patch-only strings, prefixes, ranges, and non-strings) are
`ConfigError` (exit 2).

### **[CI-breaking]** `check --diff` loads policy from the diff base by default

Under `--diff`, AgentRuleLint loads `.AgentRuleLint.jl.toml` from the same git ref
that bounds the diff (default `HEAD^1`), not from the working tree. A PR cannot
relax the policy that judges it unless you opt in with `--worktree-config`
(library: `worktree_config = true`) or an explicit `--config` / `--config-from`.
If that ref has no config file, the built-in policy applies and a notice is printed;
there is no silent fallback to the working-tree config.

### `protected-paths` optional `on` change-type filter

Each `[rules.protected-paths].paths[]` entry may set `on = ["added", …]` to report only
those diff change types. Copy events use separate classification from renames (source file
remains). Auto-protected paths ignore `on`. Empty, unknown, or duplicate `on` values are
`ConfigError` (exit 2).

### **[CI-breaking]** Bundled git via Git.jl (>= 2.32); no system git

AgentRuleLint runs **git bundled through Git.jl**, not `git` on `PATH`. Host git config and attributes
are ignored (same isolation as #154): `GIT_CONFIG_NOSYSTEM`, empty global config, `GIT_OPTIONAL_LOCKS=0`,
and related env; inherited `GIT_CONFIG_*` / repo-location env is stripped before each git child. Bundled
git **2.32** or newer is required; if Git.jl cannot provide git, AgentRuleLint fails closed (exit 2).
Plain `check` on a non-repository directory fails closed with a `GitError` naming the feature (for
example **manifest-sync**). There is no escape hatch to another git binary. Output headers record the
git path and version used for the run.

CI that assumed the runner's system git, git older than 2.32, or user `diff.renames` / hooks in git
config may see different behavior.

### **[CI-breaking]** User-supplied paths normalized; non-matching paths exit 2

Library `paths`, CLI positional paths, `--allow-paths`, and `--config` are normalized at
the input boundary (`\\` is a path separator on every OS). An explicit lint path or
`--config` target that matches no file after normalization is a `ConfigError` (exit 2)
naming the value as given and as normalized; lint no longer returns zero findings silently
for mistyped paths. `--allow-paths` globs are normalized the same way and are still matched
only against changed paths in the diff, not against the repository file list.

### **[CI-breaking]** Config file renamed to `.AgentRuleLint.jl.toml`

AgentRuleLint reads only `.AgentRuleLint.jl.toml`. Leaving `.AgentRuleLintConfig.toml`
in the repository root (alone or beside the new file) is a `ConfigError` (exit 2);
`--config-from` fails the same way when the revision still has only the old name.

Rename in your repo:

```bash
git mv .AgentRuleLintConfig.toml .AgentRuleLint.jl.toml
```

### **[CI-breaking]** Diff scope uses `git diff --text`; `.gitattributes` and `.gitmodules` protected

`check --diff` passes `--text` on all git diff invocations so changed-line selection does
not follow repository `.gitattributes`. A `git diff --numstat` probe without `--text`
that reports `-\t-` for a path is treated as binary; modified paths without line hunks
then fail closed with `GitError` (exit 2), except mode-only or pure rename/copy metadata.

`protected-paths` now auto-forbids edits to `.gitattributes` and `.gitmodules`.

Repos that change those files without review may see new `protected-paths` findings or
exit 2 when diff scope cannot resolve changed lines.

### `exit_severity` and `--exit-severity`

`check` can raise the fail threshold to `deny` or `forbid` via config
`exit_severity` or `--exit-severity`. The default remains **`warn`** (same
exit as today). `forbid` findings always fail. A CLI override is printed on
the verdict line. JSON summaries add `threshold` and `threshold_source`.

### **[CI-breaking]** `on_allow_rule = "error"` is a ConfigError

`on_allow_rule` now accepts only the rule-level vocabulary `forbid|deny|warn|allow`.
The former sentinel `"error"` is rejected with exit code 2 (`ConfigError`).

Migrate by choosing an explicit level, for example:

```toml
[rules.expect-audit]
on_allow_rule = "forbid"
```

### **[CI-breaking]** Fold-budget exhaustion is `analysis-incomplete` (not exit 3)

Constant-fold step-budget exhaustion (`FoldBudgetExceeded`) emits the built-in
integrity rule `analysis-incomplete` (`:forbid`, never expect-suppressible) with
message `analysis incomplete: constant-fold budget exceeded in <file> (<analyzer>)`.
Project-rule literal folding, shell-safety Cmd folding, and test-integrity `@test`
folding share this rule (at most one finding per file). It no longer maps to an
internal-error exit code.

Migrate notes:

- Project rules that previously truncated folding silently now fail CI with a
  `forbid` finding when the budget is exhausted.
- test-integrity's former `deny` "too complex to verify" finding could be
  suppressed with a reasoned expect; `analysis-incomplete` cannot.

### InternalError retains backtrace

Unexpected errors wrapped by `check` keep a concrete `stacktrace(catch_backtrace())`
on `InternalError`; the CLI prints that backtrace (Phase 3 /
[#66](https://github.com/yamanori99/AgentRuleLint.jl/issues/66) / [#28](https://github.com/yamanori99/AgentRuleLint.jl/issues/28)).

### Changed

#### `silent-catch` default level is `warn` (was `deny`)

With no `.AgentRuleLint.jl.toml`, `silent-catch` now defaults to **`warn`**.
Restore the previous built-in default with explicit config:

```toml
[rules.silent-catch]
level = "deny"
```

This repository’s dogfood config keeps `level = "deny"`.

#### `@inbounds`, `@generated`, `@assume_effects` are opt-in (`unsafe-boundary/strict`)

Core **`unsafe-boundary`** keeps `eval`/`@eval`, `Meta.parse`, `ccall`/`@ccall`,
`invokelatest`, `unsafe_*`, and alias/escape tracking. Strict macro checks moved to
preset **`unsafe-boundary/strict`** (same mechanism as `shell-safety`):

```toml
presets = ["unsafe-boundary/strict"]

[rules."unsafe-boundary/strict"]
level = "warn"
```

Restore pre-0.1.0 macro coverage by enabling that preset (and optionally lowering
or raising `level`). This repo enables the preset via dogfood config (protected
path; see PR description).

#### `explain` works for built-in rules that are not enabled

`agentrulelint explain <id>` resolves every built-in / preset id from `RULE_DEFS_BY_ID`,
even when the current config does not enable that rule ([#82](https://github.com/yamanori99/AgentRuleLint.jl/issues/82)).
Inactive built-ins include `status: not enabled in this config` and print
`level: <level> (default when enabled)` so the level is not read as active policy.
`unknown rule id: <id>` (exit 2) is reserved for ids that exist nowhere (not built in,
not declared under `project_rules`). Known preset names (e.g. `shell-safety`) stay
unknown but append a `did you mean <rule-id>?` hint.

`check` is unchanged.

Migrate notes:

- Scripts or goldens that expected exit 2 for `explain shell-safety/process-pattern`,
  `explain test-integrity`, or `explain unsafe-boundary` under a config that does not
  enable them must expect exit 0 and the new `status:` / default-level lines instead.

#### Built-in `intent` / `do_not` when config omits them

Rules whose config omits `intent`/`do_not` now show the built-in text in `explain`,
human, and agent output (previously empty).

#### Deterministic `agent` and piped `human` line layout

`agent` output no longer word-wraps to terminal width or `ENV["COLUMNS"]`; each
field stays on one line and long text is truncated at a fixed cap. Piped or
redirected `human` output likewise does not wrap (`COLUMNS` is ignored). Interactive
TTY `human` still wraps at the terminal width (capped at 80). Exit codes and
violation counts are unchanged.
