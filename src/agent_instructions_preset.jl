# Opt-in preset `agent-instructions`: extra protected-paths globs (no rule table).

const AGENT_INSTRUCTIONS_PRESET_REASON = "Agent instructions must not be weakened by agents."

const AGENT_INSTRUCTIONS_PRESET_PATHS = (
    ("**/AGENTS.md", AGENT_INSTRUCTIONS_PRESET_REASON),
    ("**/CLAUDE.md", AGENT_INSTRUCTIONS_PRESET_REASON),
    ("**/GEMINI.md", AGENT_INSTRUCTIONS_PRESET_REASON),
    (".github/copilot-instructions.md", AGENT_INSTRUCTIONS_PRESET_REASON),
    ("**/.agents/**", AGENT_INSTRUCTIONS_PRESET_REASON),
    ("**/.claude/**", AGENT_INSTRUCTIONS_PRESET_REASON),
    ("**/.cursor/**", AGENT_INSTRUCTIONS_PRESET_REASON),
    ("**/.cursorrules", AGENT_INSTRUCTIONS_PRESET_REASON),
)

function agent_instructions_preset_path_entries()
    out = Tuple{String, ProtectedGlobEntry}[]
    for (i, (glob, reason)) in enumerate(AGENT_INSTRUCTIONS_PRESET_PATHS)
        label = "preset $AGENT_INSTRUCTIONS_PRESET paths[$i]"
        rx = compile_path_glob(glob, label)
        push!(out, (glob, ProtectedGlobEntry(rx, reason, nothing)))
    end
    return out
end

function _protected_path_config_glob_patterns(raw::Dict, rules::Dict{String, RuleSpec})
    get(rules, PROTECTED_PATHS_RULE, nothing) === nothing && return Set{String}()
    for (id, content) in _collect_rule_tables(raw)
        id == PROTECTED_PATHS_RULE || continue
        paths = get(content, "paths", nothing)
        paths === nothing && return Set{String}()
        paths isa AbstractVector || return Set{String}()
        out = Set{String}()
        for entry in paths
            entry isa Dict || continue
            g = get(entry, "glob", nothing)
            g isa AbstractString && push!(out, normalize_path(String(g)))
        end
        return out
    end
    return Set{String}()
end

function merge_agent_instructions_preset_globs(
        globs::Vector{ProtectedGlobEntry},
        raw::Dict,
        rules::Dict{String, RuleSpec},
        presets::Vector{String},
    )
    AGENT_INSTRUCTIONS_PRESET in presets || return globs
    # Skip preset rows only when the identical glob string is already configured.
    # Overlapping patterns (e.g. configured `AGENTS.md` + preset `**/AGENTS.md`) stay
    # on the policy list so nested paths use the preset; `_match_protected_glob_entry`
    # returns the first match, so configured entries keep precedence on shared paths.
    configured = _protected_path_config_glob_patterns(raw, rules)
    out = copy(globs)
    for (glob, entry) in agent_instructions_preset_path_entries()
        normalize_path(glob) in configured && continue
        push!(out, entry)
    end
    return out
end
