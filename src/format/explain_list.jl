"""One built-in rule row for `agentrulelint explain --list` JSON output."""
struct ExplainListRuleRecord
    classification::RuleClassification.T
    default_level::Level.T
    enabled_by_default::Bool
    id::String
    preset::Union{Nothing, String}
    title::String
end

function ExplainListRuleRecord(def::RuleDef)
    return ExplainListRuleRecord(
        def.classification,
        def.default_level,
        rule_enabled_by_default(def),
        def.id,
        explain_list_json_preset(def),
        def.title,
    )
end

const EXPLAIN_LIST_DEFAULTS_NOTE =
    "Defaults when no config file is present (from RuleDef; the current config is not applied)."

"""True when the rule is enabled under `default_policy` (no config file)."""
function rule_enabled_by_default(def::RuleDef)::Bool
    return def.id in DEFAULT_ACTIVE_BUILTIN_RULE_IDS
end

function rule_enabled_by_default_wire(def::RuleDef)::String
    return rule_enabled_by_default(def) ? "on" : "off"
end

function explain_list_json_preset(def::RuleDef)
    p = rule_def_preset_name(def)
    return p == "-" ? nothing : p
end

function format_explain_list_human()
    buf = IOBuffer()
    println(buf, EXPLAIN_LIST_DEFAULTS_NOTE)
    for def in RULE_DEFS
        println(
            buf,
            def.id,
            '\t',
            wire_name(def.default_level),
            '\t',
            rule_enabled_by_default_wire(def),
            '\t',
            rule_def_preset_name(def),
            '\t',
            wire_name(def.classification),
            '\t',
            def.title,
        )
    end
    text = String(take!(buf))
    endswith(text, '\n') || (text *= '\n')
    return text
end

function _explain_list_rule_object(def::RuleDef)
    return Dict{String, Any}(
        "classification" => wire_name(def.classification),
        "default_level" => wire_name(def.default_level),
        "enabled_by_default" => rule_enabled_by_default(def),
        "id" => def.id,
        "preset" => explain_list_json_preset(def),
        "title" => def.title,
    )
end

function format_explain_list_json()
    payload = Dict{String, Any}(
        "note" => EXPLAIN_LIST_DEFAULTS_NOTE,
        "rules" => [_explain_list_rule_object(def) for def in RULE_DEFS],
    )
    text = JSON.json(_sort_json_keys(payload); pretty = 2)
    endswith(text, '\n') || (text *= '\n')
    return text
end
