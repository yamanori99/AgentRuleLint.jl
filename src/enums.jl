using EnumX

@enumx Level FORBID DENY WARN ALLOW

@enumx Origin AGENTRULELINT PRESET PROJECT

@enumx ConfigSourceKind BUILTIN PATH GIT_REF

@enumx OutputFormat HUMAN JSON

const REMOVED_AGENT_OUTPUT_FORMAT_WIRE = "agent"

function throw_if_removed_agent_output_format!(s::AbstractString, context::AbstractString)
    lowercase(strip(String(s))) == REMOVED_AGENT_OUTPUT_FORMAT_WIRE ||
        return nothing
    throw(ConfigError("output format 'agent' was removed $context (use human or json)"))
end

@enumx ExpectStatus NONE FULFILLED UNFULFILLED DELETED_TEST

@enumx SeveritySource DEFAULT CONFIG CLI

@enumx SyntaxVersionSource COMPAT RUNNING CLI

@enumx ConfigValueKind STRING LEVEL EXIT_SEVERITY BOOL STRING_ARRAY VERSION_PIN PRESET_LIST PROJECT_RULES ON_ALLOW_RULE WARN_COUNTS_AS_HANDLING PROJECT_TOML_POLICY PROTECTED_PATHS_ARRAY PROTECTED_PATH_ON RULE_ID FILES_TABLE

@enumx TestsetKwState begin
    ABSENT
    FOLD_FALSE
    FOLD_TRUE
    UNFOLDABLE
end

@enumx TestIntegrityDetection begin
    TRIVIAL_TEST
    EXIT_IN_DRIVER
    DELETED_RUNTESTS
    TEST_SKIP_COUNT
    TEST_BROKEN_COUNT
    RUNTESTS_REMOVED
    DELETED_TEST_REFERENCED
    BROAD_THROWS
    HEURISTIC_SELF_EQ
    TOL_LOOSENED
    ASSERTION_COUNT_DECREASED
end

"""How a finding participates in exit status when review preconditions are met."""
@enumx FindingDisposition MUST_FIX NEEDS_HUMAN_APPROVAL ACCEPTED_BY_CEILING INFORMATION

"""Static checker precision for built-in rules (`explain` and JSON diagnostics)."""
@enumx RuleClassification EXACT HEURISTIC PER_ROW

function wire_name(x::RuleClassification.T)::String
    s = lowercase(String(Symbol(x)))
    return replace(s, "_" => "-")
end

function wire_name(x::ConfigValueKind.T)::String
    return lowercase(String(Symbol(x)))
end

function wire_name(x::Level.T)::String
    return lowercase(String(Symbol(x)))
end

function wire_name(x::Origin.T)::String
    return lowercase(String(Symbol(x)))
end

function wire_name(x::ConfigSourceKind.T)::String
    return lowercase(String(Symbol(x)))
end

function wire_name(x::OutputFormat.T)::String
    return lowercase(String(Symbol(x)))
end

function wire_name(x::ExpectStatus.T)::String
    return lowercase(String(Symbol(x)))
end

function wire_name(x::SeveritySource.T)::String
    return lowercase(String(Symbol(x)))
end

function wire_name(x::SyntaxVersionSource.T)::String
    return lowercase(String(Symbol(x)))
end

function wire_name(x::FindingDisposition.T)::String
    s = lowercase(String(Symbol(x)))
    return replace(s, "_" => "-")
end

function parse_enum(::Type{Level.T}, s::AbstractString)::Level.T
    key = lowercase(strip(String(s)))
    for x in instances(Level.T)
        wire_name(x) == key && return x
    end
    valid = join(wire_name.(instances(Level.T)), "|")
    throw(ConfigError("unknown level '$s' (expected $valid)"))
end

function parse_enum(::Type{OutputFormat.T}, s::AbstractString)::OutputFormat.T
    key = lowercase(strip(String(s)))
    throw_if_removed_agent_output_format!(key, "in output format")
    for x in instances(OutputFormat.T)
        wire_name(x) == key && return x
    end
    valid = join(wire_name.(instances(OutputFormat.T)), "|")
    throw(ConfigError("unknown format '$s' (expected $valid)"))
end
