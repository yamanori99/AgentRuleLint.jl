# Static platform-guard wiring (JuliaSyntax); used by test_supported_platform and mutation verify.
# windows-support branch: entry points must still call require_supported_platform!() first (no-op there).

const _PLATFORM_GUARD_CALL = "require_supported_platform!"

const PLATFORM_GUARDED_ENTRY_POINTS = (
    ("src/AgentRuleLint.jl", "check"),
    ("src/AgentRuleLint.jl", "_cli_init"),
    ("src/runner.jl", "run_check_pipeline"),
)

const PLATFORM_GUARD_EXEMPT_FUNCTIONS = (
    ("src/AgentRuleLint.jl", "_cli_explain"),
)

function _platform_fn_name(node, src::AbstractString, pos::Int)
    ARL = AgentRuleLint
    ARL.syntax_kind(node) != ARL.KFunction && return ""
    for (c, cp) in ARL._child_positions(node, pos)[1]
        ARL.syntax_is_trivia(c) && continue
        ck = ARL.syntax_kind(c)
        if ck == ARL.KIdentifier
            return ARL._node_text_trim(c, src, cp)
        elseif ck == ARL.KCall
            for (cc, ccp) in ARL._child_positions(c, cp)[1]
                ARL.syntax_is_trivia(cc) && continue
                ARL.syntax_kind(cc) == ARL.KIdentifier && return ARL._node_text_trim(cc, src, ccp)
                break
            end
        end
        break
    end
    return ""
end

function _platform_call_callee(node, src::AbstractString, pos::Int)
    ARL = AgentRuleLint
    ARL.syntax_kind(node) != ARL.KCall && return ""
    for (c, cp) in ARL._child_positions(node, pos)[1]
        ARL.syntax_is_trivia(c) && continue
        ARL.syntax_kind(c) == ARL.KIdentifier && return ARL._node_text_trim(c, src, cp)
        break
    end
    return ""
end

function _platform_function_block(node, pos::Int)
    ARL = AgentRuleLint
    ARL.syntax_kind(node) != ARL.KFunction && return nothing, 0
    for (c, cp) in ARL._child_positions(node, pos)[1]
        ARL.syntax_is_trivia(c) && continue
        ARL.syntax_kind(c) == ARL.KBlock && return c, cp
    end
    return nothing, 0
end

function _platform_first_body_stmt(node, pos::Int)
    ARL = AgentRuleLint
    block, bp = _platform_function_block(node, pos)
    block === nothing && return nothing, 0
    for (s, sp) in ARL._child_positions(block, bp)[1]
        ARL.syntax_is_trivia(s) && continue
        return s, sp
    end
    return nothing, 0
end

function _platform_tree_calls_guard(node, pos::Int, src::AbstractString)
    ARL = AgentRuleLint
    found = Ref(false)

    function walk!(n, p)
        ARL.syntax_is_trivia(n) && return
        k = ARL.syntax_kind(n)
        string(k) == "Comment" && return
        if k == ARL.KCall && _platform_call_callee(n, src, p) == _PLATFORM_GUARD_CALL
            found[] = true
            return
        end
        for (c, cp) in ARL._child_positions(n, p)[1]
            found[] && return
            walk!(c, cp)
        end
        return
    end

    walk!(node, pos)
    return found[]
end

function _platform_scan_file!(rel::AbstractString, src::AbstractString, guarded_seen, exempt_seen, violations)
    ARL = AgentRuleLint
    tree = ARL.parse_source(src; filename = rel, syntax_version = VERSION)

    function walk!(node, pos)
        ARL.syntax_is_trivia(node) && return
        if ARL.syntax_kind(node) == ARL.KFunction
            name = _platform_fn_name(node, src, pos)
            key = (rel, name)
            if haskey(guarded_seen, key)
                guarded_seen[key] = true
                stmt, sp = _platform_first_body_stmt(node, pos)
                if stmt === nothing
                    push!(violations, "$rel:$name missing function body")
                else
                    callee = _platform_call_callee(stmt, src, sp)
                    callee == _PLATFORM_GUARD_CALL ||
                        push!(
                        violations,
                        "$rel:$name first body statement must be $(_PLATFORM_GUARD_CALL)!(), got $(repr(callee))",
                    )
                end
            elseif haskey(exempt_seen, key)
                exempt_seen[key] = true
                block, bp = _platform_function_block(node, pos)
                block !== nothing &&
                    _platform_tree_calls_guard(block, bp, src) &&
                    push!(violations, "$rel:$name must not call $(_PLATFORM_GUARD_CALL)!()")
            end
        end
        for (c, cp) in ARL._child_positions(node, pos)[1]
            walk!(c, cp)
        end
        return
    end

    walk!(tree, 1)
    return
end

function platform_guard_wiring_violations(repo_root::AbstractString)
    guarded_seen = Dict(p => false for p in PLATFORM_GUARDED_ENTRY_POINTS)
    exempt_seen = Dict(p => false for p in PLATFORM_GUARD_EXEMPT_FUNCTIONS)
    violations = String[]
    files = unique(vcat([p[1] for p in PLATFORM_GUARDED_ENTRY_POINTS], [p[1] for p in PLATFORM_GUARD_EXEMPT_FUNCTIONS]))
    for rel in files
        path = joinpath(repo_root, rel)
        src = AgentRuleLint.normalize_source(read(path, String))
        _platform_scan_file!(rel, src, guarded_seen, exempt_seen, violations)
    end
    for (key, seen) in guarded_seen
        seen || push!(violations, "$(key[1]): function $(key[2]) not found")
    end
    return violations
end
