# Top-level definition extraction and alpha-equivalent syntax fingerprints (no eval).

const _DEFINITION_STMT_KINDS = (KFunction, KConst, KMacro)

const _ALPHA_PLACEHOLDER_PREFIX = "§α"

struct ToplevelDefinition
    name::String
    fingerprint::String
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

function _macro_name_token(node::GreenNode, src::AbstractString, pos::Int)
    syntax_kind(node) == KMacroName || return ""
    raw = strip(_node_text(src, pos, node))
    startswith(raw, "@") && return raw[2:end]
    return raw
end

function _macrocall_def_name(node::GreenNode, src::AbstractString, pos::Int)
    syntax_kind(node) == KMacrocall || return ""
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_kind(c) == KMacroName || continue
        return _macro_name_token(c, src, cp)
    end
    return ""
end

function _block_child_stmts(block::GreenNode, block_pos::Int)
    syntax_kind(block) == KBlock || return Tuple{GreenNode, Int}[]
    out = Tuple{GreenNode, Int}[]
    for (c, cp) in _child_positions(block, block_pos)[1]
        syntax_is_trivia(c) && continue
        push!(out, (c, cp))
    end
    return out
end

function _module_body_stmts(node::GreenNode, pos::Int)
    syntax_kind(node) == KModule || return Tuple{GreenNode, Int}[]
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_kind(c) == KBlock || continue
        return _block_child_stmts(c, cp)
    end
    return Tuple{GreenNode, Int}[]
end

function _testset_body_stmts(node::GreenNode, src::AbstractString, pos::Int)
    syntax_kind(node) == KMacrocall || return Tuple{GreenNode, Int}[]
    _macrocall_def_name(node, src, pos) == "testset" || return Tuple{GreenNode, Int}[]
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_kind(c) == KBlock || continue
        return _block_child_stmts(c, cp)
    end
    return Tuple{GreenNode, Int}[]
end

function _definition_container_stmts(node::GreenNode, src::AbstractString, pos::Int)
    k = syntax_kind(node)
    if k == KModule
        return _module_body_stmts(node, pos)
    elseif k == KMacrocall
        return _testset_body_stmts(node, src, pos)
    end
    return Tuple{GreenNode, Int}[]
end

function _append_definition!(
        out::Vector{ToplevelDefinition},
        node::GreenNode,
        pos::Int,
        src::AbstractString,
    )
    k = syntax_kind(node)
    if k in _DEFINITION_STMT_KINDS
        name = _toplevel_definition_name(node, src, pos)
        name == "" && return nothing
        byte_end = pos + syntax_span(node) - 1
        fp = definition_normalized_fingerprint(node, src, pos)
        push!(out, ToplevelDefinition(name, fp, pos, byte_end))
        return nothing
    end
    nested = _definition_container_stmts(node, src, pos)
    isempty(nested) && return nothing
    for (child, cp) in nested
        _append_definition!(out, child, cp, src)
    end
    return nothing
end

function collect_toplevel_definitions(tree::GreenNode, src::AbstractString)
    out = ToplevelDefinition[]
    kind(tree) == KToplevel || return out
    for (node, pos) in _toplevel_stmt_nodes(tree)
        _append_definition!(out, node, pos, src)
    end
    return out
end

function _alpha_placeholder(counter::Int)
    return _ALPHA_PLACEHOLDER_PREFIX * string(counter) * "§"
end

function _bind_alpha!(scope::Dict{String, String}, counter::Ref{Int}, name::AbstractString)
    name = String(name)
    haskey(scope, name) && return scope[name]
    counter[] += 1
    ph = _alpha_placeholder(counter[])
    scope[name] = ph
    return ph
end

function _bind_signature_param!(scope::Dict{String, String}, counter::Ref{Int}, node::GreenNode, src::AbstractString, pos::Int)
    k = syntax_kind(node)
    if k == KIdentifier || k == KMacroName
        _bind_alpha!(scope, counter, strip(_node_text(src, pos, node)))
        return nothing
    end
    # `x::Int` or `x::Int = 1`
    if string(k) == "::"
        for (c, cp) in _child_positions(node, pos)[1]
            syntax_is_trivia(c) && continue
            syntax_kind(c) == KIdentifier && _bind_alpha!(scope, counter, strip(_node_text(src, cp, c)))
            break
        end
        return nothing
    end
    if k == KAssign
        for (c, cp) in _child_positions(node, pos)[1]
            syntax_is_trivia(c) && continue
            syntax_kind(c) == KIdentifier && _bind_alpha!(scope, counter, strip(_node_text(src, cp, c)))
            break
        end
        return nothing
    end
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        _bind_signature_param!(scope, counter, c, src, cp)
    end
    return nothing
end

function _bind_function_macro_header!(scope::Dict{String, String}, counter::Ref{Int}, node::GreenNode, src::AbstractString, pos::Int)
    k = syntax_kind(node)
    k == KFunction || k == KMacro || return nothing
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        if syntax_kind(c) == KCall
            seen_callee = false
            for (cc, cpp) in _child_positions(c, cp)[1]
                syntax_is_trivia(cc) && continue
                if !seen_callee
                    if syntax_kind(cc) == KIdentifier || syntax_kind(cc) == KMacroName
                        _bind_alpha!(scope, counter, strip(_node_text(src, cpp, cc)))
                    end
                    seen_callee = true
                    continue
                end
                syntax_kind(cc) == KParameters && break
                syntax_kind(cc) == KBlock && break
                _bind_signature_param!(scope, counter, cc, src, cpp)
            end
            break
        end
    end
    return nothing
end

function _bind_local_decl_id!(scope::Dict{String, String}, counter::Ref{Int}, node::GreenNode, src::AbstractString, pos::Int)
    k = syntax_kind(node)
    if k == KIdentifier || k == KMacroName
        _bind_alpha!(scope, counter, strip(_node_text(src, pos, node)))
        return nothing
    end
    if k == KAssign
        for (c, cp) in _child_positions(node, pos)[1]
            syntax_is_trivia(c) && continue
            syntax_kind(c) == KIdentifier && _bind_alpha!(scope, counter, strip(_node_text(src, cp, c)))
            break
        end
        return nothing
    end
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        _bind_local_decl_id!(scope, counter, c, src, cp)
    end
    return nothing
end

function _maybe_bind_before_children!(
        scope::Dict{String, String},
        counter::Ref{Int},
        node::GreenNode,
        src::AbstractString,
        pos::Int,
        in_const::Bool,
    )
    k = syntax_kind(node)
    if k == KFunction || k == KMacro
        _bind_function_macro_header!(scope, counter, node, src, pos)
    elseif k == KAssign && !in_const
        for (c, cp) in _child_positions(node, pos)[1]
            syntax_is_trivia(c) && continue
            syntax_kind(c) == KIdentifier && _bind_alpha!(scope, counter, strip(_node_text(src, cp, c)))
            break
        end
    elseif string(k) == "local" || string(k) == "let"
        _bind_local_decl_id!(scope, counter, node, src, pos)
    elseif string(k) == "for"
        for (c, cp) in _child_positions(node, pos)[1]
            syntax_is_trivia(c) && continue
            syntax_kind(c) == KIdentifier && _bind_alpha!(scope, counter, strip(_node_text(src, cp, c)))
            break
        end
    end
    return nothing
end

"""Deterministic fingerprint: preorder walk with alpha-renaming of bound names.

Function and macro names, parameters, and locally bound identifiers (assignment,
`local`, `let`, `for`) map to `§αN§` by first binding occurrence. `const` names
stay literal. Callees, types, and other free names keep trimmed source text.
"""
function definition_normalized_fingerprint(node::GreenNode, src::AbstractString, pos::Int)
    scope = Dict{String, String}()
    counter = Ref(0)
    parts = String[]
    root_const = syntax_kind(node) == KConst
    _definition_fingerprint_walk!(node, src, pos, parts, scope, counter, root_const)
    return join(parts, '\0')
end

function _definition_fingerprint_leaf_text(
        node::GreenNode,
        src::AbstractString,
        pos::Int,
        scope::Dict{String, String},
    )
    k = syntax_kind(node)
    if k == KIdentifier || k == KMacroName
        name = strip(_node_text(src, pos, node))
        ph = get(scope, name, nothing)
        ph !== nothing && return ph
        return name
    end
    syntax_is_leaf(node) || return string(k)
    return strip(_node_text(src, pos, node))
end

function _definition_fingerprint_walk!(
        node::GreenNode,
        src::AbstractString,
        pos::Int,
        parts::Vector{String},
        scope::Dict{String, String},
        counter::Ref{Int},
        in_const::Bool,
    )
    _maybe_bind_before_children!(scope, counter, node, src, pos, in_const)
    push!(parts, string(syntax_kind(node)))
    if syntax_is_leaf(node)
        push!(parts, _definition_fingerprint_leaf_text(node, src, pos, scope))
        return nothing
    end
    child_in_const = in_const || syntax_kind(node) == KConst
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        _definition_fingerprint_walk!(c, src, cp, parts, scope, counter, child_in_const)
    end
    return nothing
end

definition_fingerprint(def::ToplevelDefinition) = def.fingerprint
