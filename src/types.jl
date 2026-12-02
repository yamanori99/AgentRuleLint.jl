# Immutable value types for AgentRuleLint (parse-don't-validate).

struct Span
    start_line::Int
    start_col::Int
    end_line::Int
    end_col::Int
end

Span() = Span(0, 0, 0, 0)

function Base.isless(a::Span, b::Span)
    return (a.start_line, a.start_col, a.end_line, a.end_col) <
        (b.start_line, b.start_col, b.end_line, b.end_col)
end

struct ConfigSource
    kind::ConfigSourceKind.T
    path::String
    ref::String
    sha::String
end

ConfigSource() = ConfigSource(ConfigSourceKind.BUILTIN, "", "", "")

"""Single lint finding (`rule_id` is always a canonical slug)."""
struct Violation
    rule_id::String
    origin::Origin.T
    level::Level.T
    path::String
    span::Span
    anchor_line::Int
    fingerprint::String
    expect_status::ExpectStatus.T
    suppressed::Bool
    message::String
    intent::String
    do_not::String
    disposition::FindingDisposition.T
    fix::String
    diff_preview::String

    function Violation(
            rule_id::String,
            origin::Origin.T,
            level::Level.T,
            path::String,
            span::Span,
            anchor_line::Int,
            fingerprint::String,
            expect_status::ExpectStatus.T,
            suppressed::Bool,
            message::String,
            intent::String,
            do_not::String,
            disposition::FindingDisposition.T = FindingDisposition.MUST_FIX;
            fix::String = "",
            diff_preview::String = "",
        )
        return new(
            rule_id,
            origin,
            level,
            path,
            span,
            anchor_line,
            fingerprint,
            expect_status,
            suppressed,
            message,
            intent,
            do_not,
            disposition,
            fix,
            diff_preview,
        )
    end
end

"""Finding anchored on the file, not a source line (see `Span()` and `anchor_line == 0`)."""
function violation_is_file_level(d::Violation)
    return d.span == Span() && d.anchor_line == 0
end

struct CeilingEntry
    violations::Dict{String, Dict{String, Int}}
    expects::Dict{String, Dict{String, Int}}
end

function Base.isequal(a::CeilingEntry, b::CeilingEntry)
    return isequal(a.violations, b.violations) && isequal(a.expects, b.expects)
end

Base.:(==)(a::CeilingEntry, b::CeilingEntry) = isequal(a, b)

const DEFAULT_EXIT_SEVERITY = Level.WARN

function _check_below_threshold_invariant(
        below_threshold_count::Int,
        below_threshold_level::Union{Nothing, Level.T},
        below_threshold_mixed::Bool,
    )
    if below_threshold_count <= 0
        below_threshold_level === nothing || throw(
            InternalError("below_threshold_count == 0 requires below_threshold_level === nothing"),
        )
        below_threshold_mixed && throw(
            InternalError("below_threshold_count == 0 requires below_threshold_mixed == false"),
        )
        return
    end
    if below_threshold_mixed
        below_threshold_level === nothing || throw(
            InternalError("below_threshold_mixed requires below_threshold_level === nothing"),
        )
        return
    end
    below_threshold_level === nothing && throw(
        InternalError(
            "homogeneous below-threshold findings require below_threshold_level",
        ),
    )
    return
end

struct CheckResult
    violations::Vector{Violation}
    complete::Bool
    exit_code::Int
    config_source::ConfigSource
    suppressed_count::Int
    violation_count::Int
    ceilings::CeilingEntry
    exit_severity::Level.T
    exit_severity_source::SeveritySource.T
    baseline_exit_severity::Level.T
    baseline_exit_severity_source::SeveritySource.T
    below_threshold_count::Int
    below_threshold_level::Union{Nothing, Level.T}
    below_threshold_mixed::Bool
    git_executable::String
    git_version::String
    config_notice::String
    syntax_version::String
    syntax_version_source::SyntaxVersionSource.T
    approval_by_review::Bool
    files_tracked_checked::Union{Nothing, Int}
    files_untracked_checked::Union{Nothing, Int}
    files_skipped_not_in_worktree::Int

    function CheckResult(
            violations::Vector{Violation},
            complete::Bool,
            exit_code::Int,
            config_source::ConfigSource,
            suppressed_count::Int,
            violation_count::Int;
            ceilings::CeilingEntry = CeilingEntry(Dict(), Dict()),
            exit_severity::Level.T = DEFAULT_EXIT_SEVERITY,
            exit_severity_source::SeveritySource.T = SeveritySource.DEFAULT,
            baseline_exit_severity::Level.T = DEFAULT_EXIT_SEVERITY,
            baseline_exit_severity_source::SeveritySource.T = SeveritySource.DEFAULT,
            below_threshold_count::Int = 0,
            below_threshold_level::Union{Nothing, Level.T} = nothing,
            below_threshold_mixed::Bool = false,
            git_executable::String = "",
            git_version::String = "",
            config_notice::String = "",
            syntax_version::String = "$(VERSION.major).$(VERSION.minor)",
            syntax_version_source::SyntaxVersionSource.T = SyntaxVersionSource.RUNNING,
            approval_by_review::Bool = false,
            files_tracked_checked::Union{Nothing, Int} = nothing,
            files_untracked_checked::Union{Nothing, Int} = nothing,
            files_skipped_not_in_worktree::Int = 0,
        )
        _check_below_threshold_invariant(below_threshold_count, below_threshold_level, below_threshold_mixed)
        return new(
            violations,
            complete,
            exit_code,
            config_source,
            suppressed_count,
            violation_count,
            ceilings,
            exit_severity,
            exit_severity_source,
            baseline_exit_severity,
            baseline_exit_severity_source,
            below_threshold_count,
            below_threshold_level,
            below_threshold_mixed,
            git_executable,
            git_version,
            config_notice,
            syntax_version,
            syntax_version_source,
            approval_by_review,
            files_tracked_checked,
            files_untracked_checked,
            files_skipped_not_in_worktree,
        )
    end
end

function Base.isequal(a::CheckResult, b::CheckResult)
    return all(f -> isequal(getfield(a, f), getfield(b, f)), fieldnames(CheckResult))
end

Base.:(==)(a::CheckResult, b::CheckResult) = isequal(a, b)

struct ConfigError <: Exception
    msg::String
end

struct GitError <: Exception
    msg::String
end

struct SourceError <: Exception
    msg::String
end

"""Unexpected internal failure, optionally with a concrete catch backtrace for CLI dump.

The wrapped exception is already stringified into `msg` (`format_error`); only the
backtrace is retained separately so fields stay concrete for JETLS.
"""
struct InternalError <: Exception
    msg::String
    bt::Vector{Base.StackTraces.StackFrame}
end

InternalError(msg::AbstractString) = InternalError(String(msg), Base.StackTraces.StackFrame[])

function Base.showerror(io::IO, e::InternalError)
    return print(io, e.msg)
end

"""Dedicated constant-fold step-budget overflow (not an `ArgumentError`)."""
struct FoldBudgetExceeded <: Exception
    limit::Int
end

function Base.showerror(io::IO, e::FoldBudgetExceeded)
    return print(io, "constant fold step budget exceeded (limit ", e.limit, ")")
end

"""Single stringification for user-facing and logged errors."""
format_error(err) = sprint(showerror, err)

struct RuleSpec
    id::String
    origin::Origin.T
    level::Level.T
    intent::String
    do_not::String
    fix::String
    extra::Dict{Symbol, String}
end
public CheckResult, ConfigError, GitError, InternalError, RuleSpec, SourceError, Span, Violation

"""One built-in or preset rule: identity, defaults, and registration metadata.

`source_file` / `test_file` are basenames under `src/rules/` and `test/`.
`coverage_paths` are repo-relative paths that must exist (corpus or fixture coverage).
"""
struct RuleDef
    id::String
    origin::Origin.T
    default_level::Level.T
    intent::String
    do_not::String
    fix::String
    title::String
    classification::RuleClassification.T
    extra::Dict{Symbol, String}
    source_file::String
    test_file::String
    coverage_paths::Tuple{Vararg{String}}
end

function rule_def_to_spec(def::RuleDef)
    return RuleSpec(def.id, def.origin, def.default_level, def.intent, def.do_not, def.fix, copy(def.extra))
end

struct ShellSafetyConfig
    active::Bool
    level::Level.T
    intent::String
    do_not::String
end

ShellSafetyConfig() = ShellSafetyConfig(false, Level.DENY, "", "")

struct UnsafeBoundaryStrictConfig
    active::Bool
    level::Level.T
    intent::String
    do_not::String
end

UnsafeBoundaryStrictConfig() = UnsafeBoundaryStrictConfig(false, Level.WARN, "", "")

struct MovedDefinitionConfig
    active::Bool
    level::Level.T
    intent::String
    do_not::String
end

MovedDefinitionConfig() = MovedDefinitionConfig(false, Level.WARN, "", "")

struct ProjectRule
    id::String
    level::Level.T
    paths::Vector{String}
    path_regexes::Vector{Regex}
    forbid_literals::Vector{String}
    intent::String
    do_not::String
end

struct UnsafeBoundaryConfig
    active::Bool
    level::Level.T
    allow_modules::Vector{String}
    allow_globs::Vector{Regex}
    intent::String
    do_not::String
end

UnsafeBoundaryConfig() = UnsafeBoundaryConfig(false, Level.WARN, String[], Regex[], "", "")

struct ProtectedGlobEntry
    regex::Regex
    reason::String
    change_types::Union{Nothing, Set{String}}
end

"""Directory (repo-relative) for per-run JSONL logs; present only when `[run_log]` is set."""
struct RunLogConfig
    directory::String
end

struct PolicyBundle
    agentrulelint_version::VersionNumber
    exit_severity::Level.T
    exit_severity_source::SeveritySource.T
    presets::Vector{String}
    rules::Dict{String, RuleSpec}
    project_rules::Vector{ProjectRule}
    on_allow_rule::Level.T
    shell_safety::ShellSafetyConfig
    unsafe_boundary::UnsafeBoundaryConfig
    unsafe_boundary_strict::UnsafeBoundaryStrictConfig
    moved_definition::MovedDefinitionConfig
    config_path::String
    config_source::ConfigSource
    project_toml_policy::String
    protected_path_globs::Vector{ProtectedGlobEntry}
    run_log::Union{Nothing, RunLogConfig}
    files_exclude_regexes::Vector{Regex}
end

struct ExpectLine
    line::Int
    rule_ref::String
    reason::String
    raw::String
end

struct ParsedFile
    path::String
    source::String
    normalized::String
end

"""Per-file lint context. `tree` is the shared `GreenNode` for `.jl` head sources (`nothing` otherwise)."""
struct FileContext
    parsed::ParsedFile
    tree::Union{Nothing, JuliaSyntax.GreenNode{JuliaSyntax.SyntaxHead}}
    expects::Vector{ExpectLine}
    expect_errors::Vector{Violation}
    parse_syntax_version::VersionNumber
    parse_error::Union{Nothing, SourceError}
    symlink_text_only::Bool
end

"""`--diff` worktree symlink: `parsed` holds link text only; content rules must not run."""
function file_context_symlink_text_only(fc::FileContext)
    return fc.symlink_text_only
end

struct RuleRunContext
    root::String
    policy::PolicyBundle
    ceilings::CeilingEntry
    files::Vector{FileContext}
    parser_rev::String
end

struct FoldedStringExpr
    value::String
    byte_start::Int
    byte_end::Int
end

"""Result of a constant-fold collection walk (`budget_exceeded` means analysis was truncated).

`literal_decode_failed` means a literal leaf could not be decoded (fail-closed for forbid-literal folding).
`at_byte` is the last fold-walk byte offset when the budget was exhausted (1 if not).
"""
struct FoldCollectResult
    folds::Vector{FoldedStringExpr}
    budget_exceeded::Bool
    literal_decode_failed::Bool
    at_byte::Int

    function FoldCollectResult(
            folds::Vector{FoldedStringExpr},
            budget_exceeded::Bool,
            at_byte::Int;
            literal_decode_failed::Bool = false,
        )
        return new(folds, budget_exceeded, literal_decode_failed, at_byte)
    end
end

const KEBAB_ID = r"^[a-z][a-z0-9]*(-[a-z0-9]+)*$"

function validate_kebab_rule_id(id::AbstractString, label::AbstractString)
    s = String(id)
    occursin('/', s) && throw(ConfigError("$label: id must not contain '/' ($(s))"))
    match(KEBAB_ID, s) === nothing &&
        throw(ConfigError("$label: invalid kebab-case id ($(s))"))
    return s
end

is_fail_closed(err) =
    err isa ConfigError || err isa GitError || err isa SourceError

function origin_label(o::Origin.T)::String
    if o == Origin.AGENTRULELINT
        return "[AgentRuleLint]"
    elseif o == Origin.PRESET
        return "[Preset]"
    elseif o == Origin.PROJECT
        return "[Project]"
    else
        throw(InternalError("internal: unknown origin $o"))
    end
end

rule_display_id(r::RuleSpec) = r.id
project_rule_id(pr::ProjectRule) = "project/$(pr.id)"

function rule_ref_matches(rule_ref::String, diagnostic_rule_id::String)
    r = strip(rule_ref)
    d = strip(diagnostic_rule_id)
    r == d && return true
    d == "project/$r" && return true
    return false
end

function is_forbid_rule(policy::PolicyBundle, rule_ref::String)
    r = strip(rule_ref)
    for (_, spec) in policy.rules
        (spec.id == r || r == spec.id) && spec.level == Level.FORBID && return true
    end
    for pr in policy.project_rules
        (r == pr.id || r == project_rule_id(pr)) && pr.level == Level.FORBID && return true
    end
    return false
end
