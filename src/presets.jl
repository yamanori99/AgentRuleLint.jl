# Frozen preset rule level sets (#283 step 4). Contents are pinned in test/goldens/presets/levels.txt.

const FrozenPresetRuleLevel = @NamedTuple{preset::String, rule::String, level::Level.T}

function _build_frozen_preset_rule_levels()::Tuple{Vararg{FrozenPresetRuleLevel}}
    rows = FrozenPresetRuleLevel[]
    for name in sort(collect(String, keys(PRESET_RULE_TABLE_IDS)))
        rid = preset_rule_table_id(name)
        haskey(RULE_DEFS_BY_ID, rid) ||
            throw(InternalError("preset '$name' references unknown rule '$rid'"))
        def = RULE_DEFS_BY_ID[rid]
        def.origin == Origin.PRESET ||
            throw(InternalError("preset rule '$rid' must have Origin.PRESET"))
        push!(rows, (preset = name, rule = rid, level = def.default_level))
    end
    return Tuple(rows)
end

const FROZEN_PRESET_RULE_LEVELS = _build_frozen_preset_rule_levels()

function frozen_preset_rule_level_pairs(preset_name::String)::Tuple{Vararg{Pair{String, Level.T}}}
    out = Pair{String, Level.T}[]
    for row in FROZEN_PRESET_RULE_LEVELS
        row.preset == preset_name && push!(out, row.rule => row.level)
    end
    return Tuple(out)
end

function preset_frozen_default_level(preset_name::String, rule_id::String)::Level.T
    for (rid, lv) in frozen_preset_rule_level_pairs(preset_name)
        rid == rule_id && return lv
    end
    throw(InternalError("preset '$preset_name' has no frozen level for rule '$rule_id'"))
end

function format_frozen_preset_levels_golden()::String
    io = IOBuffer()
    for row in FROZEN_PRESET_RULE_LEVELS
        println(io, row.preset, '\t', row.rule, '\t', wire_name(row.level))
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
