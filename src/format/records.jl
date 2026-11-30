using JSON: JSON, JSONStyle, StructUtils

"""`config_source` object in JSON header records (optional keys omitted, not null)."""
struct ConfigSourceRecord
    kind::ConfigSourceKind.T
    path::Union{Nothing, String}
    ref::Union{Nothing, String}
    sha::Union{Nothing, String}
end

function ConfigSourceRecord(cs::ConfigSource)
    path = isempty(cs.path) ? nothing : cs.path
    ref = isempty(cs.ref) ? nothing : cs.ref
    sha = isempty(cs.sha) ? nothing : cs.sha
    return ConfigSourceRecord(cs.kind, path, ref, sha)
end

"""Pattern for the `parser` header field (defined once; schema `pattern` matches this)."""
const PARSER_IDENTITY_PATTERN = raw"^JuliaSyntax@[^+]+\+(?:[0-9a-f]{12}|unknown)$"

"""Pattern for the per-run `syntax_version` header field (`MAJOR.MINOR`)."""
const SYNTAX_VERSION_HEADER_PATTERN = raw"^[0-9]+\.[0-9]+$"

"""JSONL `header` object (field order matches sorted JSON key order)."""
struct HeaderRecord
    config_source::ConfigSourceRecord
    git_executable::String
    git_version::String
    julia_version::String
    parser::String
    position_encoding::String
    syntax_version::String
    syntax_version_source::SyntaxVersionSource.T
    type::String
    version::String
end

function HeaderRecord(result::CheckResult)
    return HeaderRecord(
        ConfigSourceRecord(result.config_source),
        result.git_executable,
        result.git_version,
        string(VERSION),
        parser_rev_string(),
        "utf8-codepoint-1based",
        result.syntax_version,
        result.syntax_version_source,
        "header",
        string(AGENTRULELINT_VERSION),
    )
end

"""JSONL `summary` object (field order matches sorted JSON key order)."""
struct SummaryRecord
    complete::Bool
    exit_code::Int
    files_skipped_not_in_worktree::Int
    files_tracked::Union{Nothing, Int}
    files_untracked::Union{Nothing, Int}
    rules::Int
    suppressed::Int
    threshold::Level.T
    threshold_source::SeveritySource.T
    type::String
    violations::Int
end

function SummaryRecord(result::CheckResult)
    listed = if result.approval_by_review
        must_fix_active_violations(result.violations)
    else
        active_violations(result.violations)
    end
    n_rules = length(unique(d.rule_id for d in listed))
    return SummaryRecord(
        result.complete,
        result.exit_code,
        result.files_skipped_not_in_worktree,
        result.files_tracked_checked,
        result.files_untracked_checked,
        n_rules,
        result.suppressed_count,
        result.exit_severity,
        result.exit_severity_source,
        "summary",
        result.violation_count,
    )
end

"""`agentrulelint report` JSON header line (field order matches sorted JSON key order)."""
struct ReportHeaderRecord
    agentrulelint_version::String
    julia_version::String
    parser::String
    position_encoding::String
    syntax_version::String
    syntax_version_source::SyntaxVersionSource.T
    type::String
end

function ReportHeaderRecord(result::CheckResult)
    return ReportHeaderRecord(
        string(AGENTRULELINT_VERSION),
        string(VERSION),
        parser_rev_string(),
        "utf8-codepoint-1based",
        result.syntax_version,
        result.syntax_version_source,
        "header",
    )
end

"""`agentrulelint report` JSON rule_id line."""
struct ReportRuleIdRecord
    rule_id::String
end

"""`agentrulelint report` JSON fingerprint/snippet line (field order matches sorted JSON key order)."""
struct ReportSnippetRecord
    fingerprint::String
    pattern_hash::String
    snippet::String
end

"""Span object in JSON diagnostic records (field order matches sorted JSON key order)."""
struct SpanRecord
    end_col::Int
    end_line::Int
    start_col::Int
    start_line::Int
end

SpanRecord(s::Span) = SpanRecord(s.end_col, s.end_line, s.start_col, s.start_line)

"""One JSONL `diagnostic` object (field order matches sorted JSON key order)."""
struct DiagnosticRecord
    anchor_line::Int
    classification::Union{Nothing, RuleClassification.T}
    disposition::FindingDisposition.T
    expect_status::ExpectStatus.T
    fingerprint::String
    level::Level.T
    message::String
    origin::Origin.T
    path::String
    rule_id::String
    span::SpanRecord
    suppressed::Bool
    type::String
end

function DiagnosticRecord(d::Violation)::DiagnosticRecord
    def = get(RULE_DEFS_BY_ID, d.rule_id, nothing)
    cls = def === nothing ? nothing : def.classification
    return DiagnosticRecord(
        d.anchor_line,
        cls,
        d.disposition,
        d.expect_status,
        d.fingerprint,
        d.level,
        d.message,
        d.origin,
        d.path,
        d.rule_id,
        SpanRecord(d.span),
        d.suppressed,
        "diagnostic",
    )
end

function StructUtils.lower(::JSONStyle, cs::ConfigSourceRecord)
    nt = (kind = wire_name(cs.kind),)
    cs.path === nothing || (nt = merge(nt, (path = cs.path,)))
    cs.ref === nothing || (nt = merge(nt, (ref = cs.ref,)))
    cs.sha === nothing || (nt = merge(nt, (sha = cs.sha,)))
    return nt
end

StructUtils.lower(::JSONStyle, x::ConfigSourceKind.T) = wire_name(x)
StructUtils.lower(::JSONStyle, x::Origin.T) = wire_name(x)
StructUtils.lower(::JSONStyle, x::Level.T) = wire_name(x)
StructUtils.lower(::JSONStyle, x::ExpectStatus.T) = wire_name(x)
StructUtils.lower(::JSONStyle, x::SeveritySource.T) = wire_name(x)
StructUtils.lower(::JSONStyle, x::SyntaxVersionSource.T) = wire_name(x)
StructUtils.lower(::JSONStyle, x::FindingDisposition.T) = wire_name(x)
StructUtils.lower(::JSONStyle, x::RuleClassification.T) = wire_name(x)

function StructUtils.lower(::JSONStyle, r::DiagnosticRecord)
    keys = Symbol[]
    vals = Any[]
    for name in fieldnames(DiagnosticRecord)
        sym = name
        val = getfield(r, sym)
        val === nothing && continue
        val isa FindingDisposition.T && (val = wire_name(val))
        val isa RuleClassification.T && (val = wire_name(val))
        push!(keys, sym)
        push!(vals, val)
    end
    return NamedTuple{Tuple(keys)}(Tuple(vals))
end
