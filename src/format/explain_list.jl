"""One built-in rule row for `agentrulelint explain --list` JSON output."""
struct ExplainListRuleRecord
    classification::RuleClassification.T
    default_level::Level.T
    id::String
    preset::String
    title::String
end

function ExplainListRuleRecord(def::RuleDef)
    return ExplainListRuleRecord(
        def.classification,
        def.default_level,
        def.id,
        rule_def_preset_name(def),
        def.title,
    )
end

const EXPLAIN_LIST_DEFAULTS_NOTE =
    "Built-in rule defaults from RuleDef (the current config is not applied)."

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
        "id" => def.id,
        "preset" => rule_def_preset_name(def),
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
