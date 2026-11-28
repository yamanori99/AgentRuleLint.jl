# Top-level definition extraction and identifier-normalized syntax fingerprints (no eval).

const _DEFINITION_STMT_KINDS = (KFunction, KConst, KMacro)

const _DEFINITION_NORM_ID = "§ID§"

struct ToplevelDefinition
    name::String
    node::GreenNode
    pos::Int
    byte_start::Int
    byte_end::Int
end

function _definition_stmt_callee_name(node::GreenNode, src::AbstractString, pos::Int)
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        syntax_kind(c) == KCall || continue
        kids, _ = _child_positions(c, cp)
        for (cc, cpp) in kids
            syntax_is_trivia(cc) && continue
            if syntax_is_leaf(cc) || syntax_kind(cc) == KIdentifier
                return strip(_node_text(src, cpp, cc))
            end
            break
        end
    end
    return ""
end

function _toplevel_definition_name(node::GreenNode, src::AbstractString, pos::Int)
    k = syntax_kind(node)
    if k == KFunction || k == KMacro
        return _definition_stmt_callee_name(node, src, pos)
    elseif k == KConst
        bind = _const_binding_pair(node, src, pos)
        bind === nothing && return ""
        return bind[1]
    end
    return ""
end

function collect_toplevel_definitions(tree::GreenNode, src::AbstractString)
    out = ToplevelDefinition[]
    kind(tree) == KToplevel || return out
    for (node, pos) in _toplevel_stmt_nodes(tree)
        syntax_kind(node) in _DEFINITION_STMT_KINDS || continue
        name = _toplevel_definition_name(node, src, pos)
        name == "" && continue
        byte_end = pos + syntax_span(node) - 1
        push!(out, ToplevelDefinition(name, node, pos, pos, byte_end))
    end
    return out
end

"""Deterministic fingerprint: preorder walk of the definition stmt `GreenNode`.

Identifier normalization: every `Identifier` and `macro_name` leaf is replaced
by the fixed token `$_DEFINITION_NORM_ID`; other leaves use trimmed source text;
internal nodes use JuliaSyntax kind names; trivia is skipped.
"""
function definition_normalized_fingerprint(node::GreenNode, src::AbstractString, pos::Int)
    parts = String[]
    _definition_fingerprint_walk!(node, src, pos, parts)
    return join(parts, '\0')
end

function _definition_fingerprint_leaf_text(node::GreenNode, src::AbstractString, pos::Int)
    k = syntax_kind(node)
    if k == KIdentifier || k == KMacroName
        return _DEFINITION_NORM_ID
    end
    syntax_is_leaf(node) || return string(k)
    return strip(_node_text(src, pos, node))
end

function _definition_fingerprint_walk!(node::GreenNode, src::AbstractString, pos::Int, parts::Vector{String})
    push!(parts, string(syntax_kind(node)))
    if syntax_is_leaf(node)
        push!(parts, _definition_fingerprint_leaf_text(node, src, pos))
        return nothing
    end
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        _definition_fingerprint_walk!(c, src, cp, parts)
    end
    return nothing
end

function definition_fingerprint(def::ToplevelDefinition, src::AbstractString)
    return definition_normalized_fingerprint(def.node, src, def.pos)
end