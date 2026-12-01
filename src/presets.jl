# Frozen preset rule level sets (#283 step 4). Contents are pinned in test/goldens/presets/levels.txt.

"""Built-in presets that only adjust policy (no dedicated `rules.<id>` row)."""
const POLICY_ONLY_PRESET_RULE_SETS = Dict{String, Vector{Pair{String, Level.T}}}()

function _build_frozen_preset_level_sets()::Dict{String, Vector{Pair{String, Level.T}}}
    out = Dict{String, Vector{Pair{String, Level.T}}}()
    for name in sort(collect(String, keys(PRESET_RULE_TABLE_IDS)))
        rid = preset_rule_table_id(name)
        haskey(RULE_DEFS_BY_ID, rid) ||
            throw(InternalError("preset '$name' references unknown rule '$rid'"))
        def = RULE_DEFS_BY_ID[rid]
        def.origin == Origin.PRESET ||
            throw(InternalError("preset rule '$rid' must have Origin.PRESET"))
        out[name] = Pair{String, Level.T}[rid => def.default_level]
    end
    return out
end

const FROZEN_PRESET_LEVEL_SETS = _build_frozen_preset_level_sets()

function frozen_preset_rule_level_pairs(preset_name::String)::Vector{Pair{String, Level.T}}
    return get(FROZEN_PRESET_LEVEL_SETS, preset_name, Pair{String, Level.T}[])
end

function preset_frozen_default_level(preset_name::String, rule_id::String)::Level.T
    pairs = frozen_preset_rule_level_pairs(preset_name)
    for p in pairs
        p.first == rule_id && return p.second
    end
    throw(InternalError("preset '$preset_name' has no frozen level for rule '$rule_id'"))
end

function format_frozen_preset_levels_golden()::String
    io = IOBuffer()
    for name in sort(collect(String, keys(FROZEN_PRESET_LEVEL_SETS)))
        for (rid, lv) in frozen_preset_rule_level_pairs(name)
            println(io, name, '\t', rid, '\t', wire_name(lv))
        end
    end
    text = String(take!(io))
    endswith(text, '\n') || (text *= '\n')
    return text
end

function _validate_preset_rule_tables!(presets::Vector{String}, rules::Dict{String, RuleSpec})
    for preset_name in sort(collect(String, keys(PRESET_RULE_TABLE_IDS)))
        for (rid, _) in frozen_preset_rule_level_pairs(preset_name)
            haskey(rules, rid) || continue
            preset_name in presets && continue
            throw(
                ConfigError(
                    "rules.$rid requires presets = [\"$preset_name\"] (preset table without active preset)",
                ),
            )
        end
    end
    return nothing
end

function _preset_rule_config_fields(
        presets::Vector{String},
        rules::Dict{String, RuleSpec},
        preset_name::String,
        inactive_level::Level.T,
    )
    active = preset_name in presets
    !active && return false, inactive_level, "", ""
    rid = preset_rule_table_id(preset_name)
    spec = get(rules, rid, nothing)
    default_level = preset_frozen_default_level(preset_name, rid)
    level = spec === nothing ? default_level : spec.level
    intent = spec === nothing ? "" : spec.intent
    do_not = spec === nothing ? "" : spec.do_not
    return true, level, intent, do_not
end
