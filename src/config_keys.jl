# Declarative config key tables (loader validation; schema generation is #105 3b).

struct ConfigKeyEntry
    key::String
    kind::ConfigValueKind.T
    required::Bool
end

function config_key_names(table::AbstractVector{ConfigKeyEntry})::Set{String}
    return Set(entry.key for entry in table)
end

const RULE_COMMON_CONFIG_TABLE = [
    ConfigKeyEntry("level", ConfigValueKind.LEVEL, false),
    ConfigKeyEntry("intent", ConfigValueKind.STRING, false),
    ConfigKeyEntry("do_not", ConfigValueKind.STRING, false),
]

const RULE_EXTRA_CONFIG_TABLE = Dict{String, Vector{ConfigKeyEntry}}(
    "expect-audit" => [ConfigKeyEntry("on_allow_rule", ConfigValueKind.ON_ALLOW_RULE, false)],
    "silent-catch" => [
        ConfigKeyEntry("warn_counts_as_handling", ConfigValueKind.WARN_COUNTS_AS_HANDLING, false),
    ],
    "unsafe-boundary" => [
        ConfigKeyEntry("allow_modules", ConfigValueKind.STRING_ARRAY, false),
        ConfigKeyEntry("allow_globs", ConfigValueKind.STRING_ARRAY, false),
    ],
    "protected-paths" => [
        ConfigKeyEntry("project_toml_policy", ConfigValueKind.PROJECT_TOML_POLICY, false),
        ConfigKeyEntry("paths", ConfigValueKind.PROTECTED_PATHS_ARRAY, false),
    ],
)

function rule_config_key_table(rule_id::String)::Vector{ConfigKeyEntry}
    extras = get(RULE_EXTRA_CONFIG_TABLE, rule_id, ConfigKeyEntry[])
    return vcat(RULE_COMMON_CONFIG_TABLE, extras)
end

const PROTECTED_PATH_ENTRY_TABLE = [
    ConfigKeyEntry("glob", ConfigValueKind.STRING, true),
    ConfigKeyEntry("reason", ConfigValueKind.STRING, true),
    ConfigKeyEntry("on", ConfigValueKind.PROTECTED_PATH_ON, false),
]

const PROJECT_RULE_CONFIG_TABLE = [
    ConfigKeyEntry("id", ConfigValueKind.RULE_ID, true),
    ConfigKeyEntry("level", ConfigValueKind.LEVEL, false),
    ConfigKeyEntry("paths", ConfigValueKind.STRING_ARRAY, false),
    ConfigKeyEntry("forbid_literals", ConfigValueKind.STRING_ARRAY, false),
    ConfigKeyEntry("intent", ConfigValueKind.STRING, false),
    ConfigKeyEntry("do_not", ConfigValueKind.STRING, false),
]

const TOP_LEVEL_CONFIG_TABLE = [
    ConfigKeyEntry("agentrulelint_version", ConfigValueKind.VERSION_PIN, true),
    ConfigKeyEntry("default_format", ConfigValueKind.OUTPUT_FORMAT, false),
    ConfigKeyEntry("exit_severity", ConfigValueKind.EXIT_SEVERITY, false),
    ConfigKeyEntry("max_hits_per_rule", ConfigValueKind.INTEGER, false),
    ConfigKeyEntry("presets", ConfigValueKind.PRESET_LIST, false),
    ConfigKeyEntry("project_rules", ConfigValueKind.PROJECT_RULES, false),
]

const AGENT_INSTRUCTIONS_PRESET = "agent-instructions"

const PRESET_RULE_TABLE_IDS = Dict{String, String}(
    "moved-definition" => "moved-definition",
    "shell-safety" => "shell-safety/process-pattern",
    "unsafe-boundary/strict" => "unsafe-boundary/strict",
)

const RULE_DEF_PRESET_NAME = Dict{String, String}(
    k => String(p) for (p, k) in PRESET_RULE_TABLE_IDS
)

"""Preset name that activates a built-in rule, or `"-"` when it is not preset-gated."""
function rule_def_preset_name(def::RuleDef)::String
    def.origin == Origin.PRESET || return "-"
    return get(RULE_DEF_PRESET_NAME, def.id, "-")
end

"""Presets that adjust loader policy without a dedicated `rules.<id>` table."""
const POLICY_ONLY_PRESET_NAMES = (AGENT_INSTRUCTIONS_PRESET,)

function preset_rule_table_id(preset_name::String)::String
    return PRESET_RULE_TABLE_IDS[preset_name]
end

function config_enum_wire_names(::Type{Level.T})::String
    return join(wire_name.(instances(Level.T)), "|")
end

function config_enum_wire_names(::Type{OutputFormat.T})::String
    return join(wire_name.(instances(OutputFormat.T)), "|")
end

function config_exit_severity_wire_names()::String
    return join((wire_name(x) for x in instances(Level.T) if x != Level.ALLOW), "|")
end
