# Declarative config key tables (loader validation; schema generation is #105 3b).

struct ConfigKeyEntry
    key::String
    kind::Symbol
    required::Bool
end

function config_key_names(table::AbstractVector{ConfigKeyEntry})::Set{String}
    return Set(entry.key for entry in table)
end

const LEVEL_CONFIG_KIND = :level
const OUTPUT_FORMAT_CONFIG_KIND = :output_format
const EXIT_SEVERITY_CONFIG_KIND = :exit_severity

const RULE_COMMON_CONFIG_TABLE = [
    ConfigKeyEntry("level", LEVEL_CONFIG_KIND, false),
    ConfigKeyEntry("intent", :string, false),
    ConfigKeyEntry("do_not", :string, false),
]

const RULE_EXTRA_CONFIG_TABLE = Dict{String, Vector{ConfigKeyEntry}}(
    "expect-audit" => [ConfigKeyEntry("on_allow_rule", :on_allow_rule, false)],
    "silent-catch" => [ConfigKeyEntry("warn_counts_as_handling", :warn_counts_as_handling, false)],
    "unsafe-boundary" => [
        ConfigKeyEntry("allow_modules", :string_array, false),
        ConfigKeyEntry("allow_globs", :string_array, false),
    ],
    "protected-paths" => [
        ConfigKeyEntry("project_toml_policy", :project_toml_policy, false),
        ConfigKeyEntry("paths", :protected_paths_array, false),
    ],
)

function rule_config_key_table(rule_id::String)::Vector{ConfigKeyEntry}
    extras = get(RULE_EXTRA_CONFIG_TABLE, rule_id, ConfigKeyEntry[])
    return vcat(RULE_COMMON_CONFIG_TABLE, extras)
end

const PROTECTED_PATH_ENTRY_TABLE = [
    ConfigKeyEntry("glob", :string, true),
    ConfigKeyEntry("reason", :string, true),
    ConfigKeyEntry("on", :protected_path_on, false),
]

const PROJECT_RULE_CONFIG_TABLE = [
    ConfigKeyEntry("id", :rule_id, true),
    ConfigKeyEntry("level", LEVEL_CONFIG_KIND, false),
    ConfigKeyEntry("paths", :string_array, false),
    ConfigKeyEntry("forbid_literals", :string_array, false),
    ConfigKeyEntry("intent", :string, false),
    ConfigKeyEntry("do_not", :string, false),
]

const TOP_LEVEL_CONFIG_TABLE = [
    ConfigKeyEntry("agentrulelint_version", :version_pin, true),
    ConfigKeyEntry("default_format", OUTPUT_FORMAT_CONFIG_KIND, false),
    ConfigKeyEntry("exit_severity", EXIT_SEVERITY_CONFIG_KIND, false),
    ConfigKeyEntry("max_hits_per_rule", :integer, false),
    ConfigKeyEntry("presets", :preset_list, false),
    ConfigKeyEntry("project_rules", :project_rules, false),
]

const ACTIVE_PRESET_REGISTRY = (
    ("shell-safety", "shell-safety/process-pattern"),
    ("unsafe-boundary/strict", "unsafe-boundary/strict"),
)

function config_enum_wire_names(::Type{Level.T})::String
    return join(wire_name.(instances(Level.T)), "|")
end

function config_enum_wire_names(::Type{OutputFormat.T})::String
    return join(wire_name.(instances(OutputFormat.T)), "|")
end

function config_exit_severity_wire_names()::String
    return join((wire_name(x) for x in instances(Level.T) if x != Level.ALLOW), "|")
end
