# Public schema contract and SemVer

The pinned JSON under `schemas/` is the public contract for AgentRuleLint
releases. The package version in `Project.toml` is the single source of version
truth and must follow SemVer against schema and fingerprint changes since the
last release tag.

## Contract surface

- `schemas/check-jsonl.schema.json` — **output** variance (`--format=json` JSONL).
- `schemas/config.schema.json` — **input** variance (`.AgentRuleLint.jl.toml` after TOML-to-JSON parsing).
- Diagnostic fingerprint generation is currently **v1** (`^v1:[0-9a-f]{40}$` in the json schema).

Any other file under `schemas/` is not admitted until it has an explicit direction
in `SCHEMA_CONTRACT_FILE_DIRECTION` in `test/schema_contract_lib.jl`; otherwise the
gate classifies it as breaking (`schema file has no contract direction`).

Exit codes in the json `summary` record are part of the contract:

| Code | Meaning |
|------|---------|
| 0 | Check completed; no active violations at configured severity |
| 1 | Check completed; at least one active violation |
| 2 | Usage, configuration, git, or source error (`ArgumentError`, `ConfigError`, `GitError`, `SourceError`) |
| 3 | Internal error (`InternalError` or an unexpected exception) |

`.agentrulelint/ceilings.toml` is validated by the loader; a pinned ceilings
schema may be added later in `schemas/` with direction **input** when it lands.

Not contract: `human` format text (golden tests only). `sarif` and
`github` follow their upstream specifications.

## Reader rule

Consumers must ignore unknown object fields and must accept unknown enum
values. That makes optional schema property additions and enum value additions
compatible within a minor (or 0.x patch) series on both input and output schemas.

On **output** schemas, making a field optional (`required` removed) is **breaking**
because readers that relied on the field always being present may fail.

## Classification table

Rules not listed here are **breaking** in both directions (fail-closed), including
type changes, property removal, and unrecognized keys.

| Change | Input (`config.schema.json`) | Output (`check-jsonl.schema.json`) |
|--------|------------------------------|--------------------------------------|
| Optional property added | Compatible | Compatible |
| Required property added | Breaking | Compatible |
| Required property removed | Compatible | Breaking |
| Property removed | Breaking | Breaking |
| Enum value added | Compatible | Compatible |

Adding `agent-instructions` to the config `presets` enum is **compatible** (input schema).
| Enum value removed | Breaking | Breaking |
| `description`, `title`, or `$comment` only | No bump | No bump |

Fingerprint generation change in `src/fingerprints.jl` is always breaking.

Required bump when changes affect the table above:

- **Breaking:** major (minor while `0.x`).
- **Compatible:** minor (patch or minor while `0.x`).

Before the first release tag exists, the check prints `skipped: no release tag`
and does not enforce a bump.

## Output format

`--format=json` writes JSONL: one object per line, in this order: `header`,
zero or more `diagnostic` records, then `summary`.

Config-driven run logs (see `[run_log]` in `schemas/config.schema.json`) reuse the
same `diagnostic` and `summary` records and extend the `header` with extra keys
(`invocation_argv`, diff and HEAD SHAs, `started_at`, `worktree_dirty`, `error_class`).
Those header keys are not part of `check-jsonl.schema.json` and are not emitted by
`--format=json`; consumers must ignore unknown keys.

Field shapes: [`schemas/check-jsonl.schema.json`](../schemas/check-jsonl.schema.json).
