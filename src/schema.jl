using JSON: JSON

const CHECK_JSONL_SCHEMA_ID =
    "https://github.com/yamanori99/AgentRuleLint.jl/schemas/check-jsonl.schema.json"
const CONFIG_SCHEMA_ID =
    "https://github.com/yamanori99/AgentRuleLint.jl/schemas/config.schema.json"
const EXPLAIN_LIST_SCHEMA_ID =
    "https://github.com/yamanori99/AgentRuleLint.jl/schemas/explain-list.schema.json"
const JSON_SCHEMA_DRAFT = "https://json-schema.org/draft/2020-12/schema"

const CONFIG_SCHEMA_RULE_ID_PATTERN = KEBAB_ID.pattern
const CONFIG_SCHEMA_VERSION_PIN_PATTERN = raw"^[0-9]+\.[0-9]+$"

"""Cross-field config rules enforced only by the loader; listed in `config_schema` description."""
const CONFIG_SCHEMA_LOADER_ONLY_RULES = (
    "agentrulelint_version pin must match the loaded AgentRuleLint package MAJOR.MINOR.",
    "Integrity rule ids (analysis-incomplete, protected-paths, ceiling-ratchet, scope-paths) must use level = forbid.",
    "rules.\"shell-safety/process-pattern\" requires presets to include \"shell-safety\".",
    "rules.\"unsafe-boundary/strict\" requires presets to include \"unsafe-boundary/strict\".",
    "Only built-in and preset rule table ids registered in RULE_DEFS_BY_ID may appear under rules.",
    "Duplicate rules.<id> entries and rules / rules.* table shape constraints are loader-only.",
    "Built-in rule injection and preset activation follow loader policy beyond this schema.",
    "rules.<built-in id> must not set intent or do_not (use agentrulelint explain <rule-id>).",
)

schema_overrides(::Type) = Dict{Symbol, Dict{String, Any}}()

const RUN_LOG_HEADER_OPTIONAL_PROPERTIES = Dict{String, Any}(
    "invocation_argv" => Dict{String, Any}(
        "type" => "array",
        "items" => Dict{String, Any}("type" => "string"),
        "description" => "CLI argv after the program name (repo-relative paths only); run log only.",
    ),
    "diff_base_ref" => Dict{String, Any}(
        "type" => ["string", "null"],
        "description" => "Resolved diff base ref when --diff is used; run log only.",
    ),
    "diff_base_sha" => Dict{String, Any}(
        "type" => ["string", "null"],
        "description" => "Commit SHA for diff_base_ref; run log only.",
    ),
    "head_sha" => Dict{String, Any}(
        "type" => "string",
        "description" => "HEAD commit SHA at run start; run log only.",
    ),
    "started_at" => Dict{String, Any}(
        "type" => "string",
        "description" => "Run start time (UTC RFC 3339); run log only.",
    ),
    "worktree_dirty" => Dict{String, Any}(
        "type" => "boolean",
        "description" => "Whether the working tree had unstaged or uncommitted changes; run log only.",
    ),
    "error_class" => Dict{String, Any}(
        "type" => ["string", "null"],
        "description" => "Exception class name when the check did not complete normally; run log only.",
    ),
)

function schema_overrides(::Type{HeaderRecord})
    return Dict(
        :type => Dict{String, Any}("const" => "header"),
        :position_encoding => Dict{String, Any}("const" => "utf8-codepoint-1based"),
        :parser => Dict{String, Any}(
            "pattern" => PARSER_IDENTITY_PATTERN,
            "description" =>
                "Loaded JuliaSyntax identity: JuliaSyntax@<package version>+<git-tree-sha1 prefix or unknown>. Identifies the parser package on disk, not the running Julia (see julia_version).",
        ),
        :syntax_version => Dict{String, Any}(
            "pattern" => SYNTAX_VERSION_HEADER_PATTERN,
            "description" =>
                "Julia language version string passed to JuliaSyntax parseall for this check run (MAJOR.MINOR).",
        ),
        :syntax_version_source => _schema_enum(SyntaxVersionSource.T),
    )
end

function schema_overrides(::Type{DiagnosticRecord})
    return Dict(
        :type => Dict{String, Any}("const" => "diagnostic"),
        :fingerprint => Dict{String, Any}("pattern" => raw"^v1:[0-9a-f]{40}$"),
        :message => Dict{String, Any}("description" => "Unstable in 0.1.0."),
    )
end

function schema_overrides(::Type{SummaryRecord})
    null_int = Dict{String, Any}("type" => ["integer", "null"])
    return Dict(
        :type => Dict{String, Any}("const" => "summary"),
        :exit_code => Dict{String, Any}("minimum" => 0, "maximum" => 3),
        :files_tracked => null_int,
        :files_untracked => null_int,
    )
end

function _enum_wire_names(@nospecialize(T::Type))
    return sort(collect(String, wire_name.(instances(T))))
end

function _schema_enum(@nospecialize(T::Type))
    return Dict{String, Any}("type" => "string", "enum" => _enum_wire_names(T))
end

function _field_type_schema(@nospecialize(typ::Type))
    typ === Bool && return Dict{String, Any}("type" => "boolean")
    typ <: Integer && return Dict{String, Any}("type" => "integer")
    typ <: AbstractString && return Dict{String, Any}("type" => "string")
    typ <: Origin.T && return _schema_enum(Origin.T)
    typ <: Level.T && return _schema_enum(Level.T)
    typ <: ExpectStatus.T && return _schema_enum(ExpectStatus.T)
    typ <: ConfigSourceKind.T && return _schema_enum(ConfigSourceKind.T)
    typ <: SeveritySource.T && return _schema_enum(SeveritySource.T)
    typ <: SyntaxVersionSource.T && return _schema_enum(SyntaxVersionSource.T)
    typ <: FindingDisposition.T && return _schema_enum(FindingDisposition.T)
    typ <: RuleClassification.T && return _schema_enum(RuleClassification.T)
    typ isa Union && _is_optional_union(typ) && return _field_type_schema(optional_union_some(typ))
    _is_record_struct(typ) && return _record_object_schema(typ)
    throw(InternalError("no JSON schema mapping for field type $typ"))
end

function _is_record_struct(@nospecialize(typ::Type))
    return typ === SpanRecord || typ === ConfigSourceRecord || typ === HeaderRecord ||
        typ === DiagnosticRecord || typ === SummaryRecord || typ === ExplainListRuleRecord
end

function _is_optional_union(@nospecialize(typ::Type))
    typ isa Union || return false
    return Nothing in Base.uniontypes(typ)
end

function optional_union_some(@nospecialize(typ::Type))
    others = filter(!=(Nothing), Base.uniontypes(typ))
    length(others) == 1 || throw(InternalError("unsupported Union for schema: $typ"))
    return only(others)
end

function _field_schema_required(@nospecialize(typ::Type))
    return !_is_optional_union(typ)
end

function _record_object_schema(@nospecialize(T::Type))
    props = Dict{String, Any}()
    required = String[]
    overrides = schema_overrides(T)
    for (name, typ) in zip(fieldnames(T), fieldtypes(T))
        key = string(name)
        prop = _field_type_schema(typ)
        if haskey(overrides, name)
            prop = merge(prop, overrides[name])
        end
        props[key] = prop
        _field_schema_required(typ) && push!(required, key)
    end
    sort!(required)
    return Dict{String, Any}(
        "type" => "object",
        "required" => required,
        "properties" => props,
        "additionalProperties" => false,
    )
end

function output_schema()
    ver = string(AGENTRULELINT_VERSION)
    header = _record_object_schema(HeaderRecord)
    header_props = header["properties"]
    for (k, v) in RUN_LOG_HEADER_OPTIONAL_PROPERTIES
        header_props[k] = v
    end
    diagnostic = _record_object_schema(DiagnosticRecord)
    summary = _record_object_schema(SummaryRecord)
    return Dict{String, Any}(
        "\$schema" => JSON_SCHEMA_DRAFT,
        "\$id" => CHECK_JSONL_SCHEMA_ID,
        "title" => "AgentRuleLint check JSONL",
        "description" =>
            "One JSON object per line from \`agentrulelint check --format=json\`. Fields marked unstable may change in $ver without a major bump.",
        "type" => "array",
        "items" => Dict{String, Any}(
            "oneOf" => [
                Dict{String, Any}("\$ref" => "#/\$defs/header"),
                Dict{String, Any}("\$ref" => "#/\$defs/diagnostic"),
                Dict{String, Any}("\$ref" => "#/\$defs/summary"),
            ],
        ),
        "\$defs" => Dict{String, Any}(
            "header" => header,
            "diagnostic" => diagnostic,
            "summary" => summary,
        ),
    )
end

function _sort_json_keys(x)
    if x isa Dict
        return Dict{String, Any}(k => _sort_json_keys(x[k]) for k in sort(collect(keys(x)); by = String))
    elseif x isa AbstractVector
        return [_sort_json_keys(v) for v in x]
    end
    return x
end

function schema_json_text(schema::Dict{String, Any})
    text = JSON.json(_sort_json_keys(schema); pretty = 2)
    endswith(text, '\n') || (text *= '\n')
    return text
end

const SCHEMAS_DIR = normpath(joinpath(@__DIR__, "..", "schemas"))

function _sorted_wire_names(@nospecialize(T::Type))
    return sort(collect(String, wire_name.(instances(T))))
end

function _config_value_kind_schema(kind::ConfigValueKind.T)
    if kind == ConfigValueKind.STRING
        return Dict{String, Any}("type" => "string")
    elseif kind == ConfigValueKind.LEVEL
        return Dict{String, Any}("type" => "string", "enum" => _sorted_wire_names(Level.T))
    elseif kind == ConfigValueKind.EXIT_SEVERITY
        vals = [wire_name(x) for x in instances(Level.T) if x != Level.ALLOW]
        return Dict{String, Any}("type" => "string", "enum" => sort(collect(String, vals)))
    elseif kind == ConfigValueKind.BOOL
        return Dict{String, Any}("type" => "boolean")
    elseif kind == ConfigValueKind.STRING_ARRAY
        return Dict{String, Any}("type" => "array", "items" => Dict{String, Any}("type" => "string"))
    elseif kind == ConfigValueKind.VERSION_PIN
        return Dict{String, Any}(
            "type" => "string",
            "pattern" => CONFIG_SCHEMA_VERSION_PIN_PATTERN,
        )
    elseif kind == ConfigValueKind.PRESET_LIST
        names = sort(collect(String, KNOWN_PRESET_NAMES))
        return Dict{String, Any}(
            "type" => "array",
            "items" => Dict{String, Any}("type" => "string", "enum" => names),
        )
    elseif kind == ConfigValueKind.PROJECT_RULES
        return Dict{String, Any}(
            "type" => "array",
            "items" => _config_table_object_schema(PROJECT_RULE_CONFIG_TABLE),
        )
    elseif kind == ConfigValueKind.ON_ALLOW_RULE
        return Dict{String, Any}("type" => "string", "enum" => _sorted_wire_names(Level.T))
    elseif kind == ConfigValueKind.WARN_COUNTS_AS_HANDLING
        return Dict{String, Any}("type" => "boolean")
    elseif kind == ConfigValueKind.PROJECT_TOML_POLICY
        return Dict{String, Any}("type" => "string", "enum" => [DEFAULT_PROJECT_TOML_POLICY])
    elseif kind == ConfigValueKind.PROTECTED_PATHS_ARRAY
        return Dict{String, Any}(
            "type" => "array",
            "items" => _config_table_object_schema(PROTECTED_PATH_ENTRY_TABLE),
        )
    elseif kind == ConfigValueKind.PROTECTED_PATH_ON
        items = sort(collect(String, PROTECTED_PATH_CHANGE_TYPES))
        return Dict{String, Any}(
            "type" => "array",
            "items" => Dict{String, Any}("type" => "string", "enum" => items),
            "minItems" => 1,
        )
    elseif kind == ConfigValueKind.RULE_ID
        return Dict{String, Any}("type" => "string", "pattern" => CONFIG_SCHEMA_RULE_ID_PATTERN)
    else
        throw(InternalError("no JSON schema mapping for ConfigValueKind $kind"))
    end
end

function _config_table_object_schema(table::AbstractVector{ConfigKeyEntry})
    props = Dict{String, Any}()
    required = String[]
    for entry in table
        props[entry.key] = _config_value_kind_schema(entry.kind)
        entry.required && push!(required, entry.key)
    end
    sort!(required)
    return Dict{String, Any}(
        "type" => "object",
        "properties" => props,
        "required" => required,
        "additionalProperties" => false,
    )
end

function _rules_section_schema()
    ids = sort(collect(keys(RULE_DEFS_BY_ID)))
    props = Dict{String, Any}(id => _config_table_object_schema(rule_config_key_table(id)) for id in ids)
    return Dict{String, Any}(
        "type" => "object",
        "description" => "Per-rule tables for built-in and preset rule ids.",
        "properties" => props,
        "additionalProperties" => false,
    )
end

function schema_overrides(::Type{ExplainListRuleRecord})
    preset_enum = sort(collect(String, keys(PRESET_RULE_TABLE_IDS)))
    preset_key = only(filter(==(Symbol("preset")), fieldnames(ExplainListRuleRecord)))
    return Dict(
        preset_key => Dict{String, Any}(
            "type" => ["string", "null"],
            "description" => "Preset that activates this rule, or null when none.",
            "enum" => vcat(preset_enum, [nothing]),
        ),
    )
end

function explain_list_schema()
    ver = string(AGENTRULELINT_VERSION)
    rule_schema = _record_object_schema(ExplainListRuleRecord)
    return Dict{String, Any}(
        "\$schema" => JSON_SCHEMA_DRAFT,
        "\$id" => EXPLAIN_LIST_SCHEMA_ID,
        "title" => "AgentRuleLint explain --list JSON",
        "description" =>
            "JSON object from \`agentrulelint explain --list --format=json\` for AgentRuleLint $ver. No-config defaults from RuleDef; the current config is not applied.",
        "type" => "object",
        "required" => ["note", "rules"],
        "properties" => Dict{String, Any}(
            "note" => Dict{String, Any}(
                "type" => "string",
                "const" => EXPLAIN_LIST_DEFAULTS_NOTE,
            ),
            "rules" => Dict{String, Any}(
                "type" => "array",
                "items" => rule_schema,
                "minItems" => length(RULE_DEFS),
                "maxItems" => length(RULE_DEFS),
            ),
        ),
        "additionalProperties" => false,
    )
end

function config_schema()
    ver = string(AGENTRULELINT_VERSION)
    loader_only = join("- " .* collect(String, CONFIG_SCHEMA_LOADER_ONLY_RULES), "\n")
    top_props = Dict{String, Any}()
    required = String[]
    for entry in TOP_LEVEL_CONFIG_TABLE
        top_props[entry.key] = _config_value_kind_schema(entry.kind)
        entry.required && push!(required, entry.key)
    end
    top_props["rules"] = _rules_section_schema()
    top_props["run_log"] = _config_table_object_schema(RUN_LOG_CONFIG_TABLE)
    sort!(required)
    return Dict{String, Any}(
        "\$schema" => JSON_SCHEMA_DRAFT,
        "\$id" => CONFIG_SCHEMA_ID,
        "title" => "AgentRuleLint config",
        "description" =>
            "`$(CONFIG_FILENAME)` parsed to JSON (TOML tables) for AgentRuleLint $ver. Loader-only cross-field rules (not expressible in JSON Schema):\n$loader_only",
        "type" => "object",
        "properties" => top_props,
        "required" => required,
        "additionalProperties" => false,
    )
end

function write_schemas()
    mkpath(SCHEMAS_DIR)
    write(joinpath(SCHEMAS_DIR, "check-jsonl.schema.json"), schema_json_text(output_schema()))
    write(joinpath(SCHEMAS_DIR, "config.schema.json"), schema_json_text(config_schema()))
    write(joinpath(SCHEMAS_DIR, "explain-list.schema.json"), schema_json_text(explain_list_schema()))
    return nothing
end
public config_schema, output_schema, write_schemas
