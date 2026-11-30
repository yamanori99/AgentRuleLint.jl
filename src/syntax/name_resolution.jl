# Resolve macro and call callee names from JuliaSyntax trees (not source slices).

function _syntax_ident_leaf(node::GreenNode, src::AbstractString, pos::Int)
    kind(node) == KIdentifier || throw(InternalError("expected Identifier for name leaf"))
    return _identifier_name(node, src, pos)
end

function _syntax_quote_symbol_leaf(node::GreenNode, src::AbstractString, pos::Int)
    kind(node) == KQuote || throw(InternalError("expected quote node for symbol property"))
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        if kind(c) == KIdentifier
            return _syntax_ident_leaf(c, src, cp)
        elseif kind(c) == KQuote
            return _syntax_quote_symbol_leaf(c, src, cp)
        elseif kind(c) == KParens
            for (pc, pcp) in _child_positions(c, cp)[1]
                syntax_is_trivia(pc) && continue
                kind(pc) == KIdentifier && return _syntax_ident_leaf(pc, src, pcp)
            end
        elseif kind(c) == KAt || string(kind(c)) == ":"
            continue
        end
    end
    throw(InternalError("unresolved quoted property callee name"))
end

function _syntax_var_string_leaf(node::GreenNode, src::AbstractString, pos::Int)
    kind(node) == KVar || throw(InternalError("expected var node for var\"...\" name"))
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        kind(c) == KIdentifier && return _syntax_ident_leaf(c, src, cp)
    end
    throw(InternalError("unresolved var\"...\" name"))
end

function _syntax_macro_name_bare_node(node::GreenNode, src::AbstractString, pos::Int)
    kind(node) == KMacroName || throw(InternalError("expected macro_name node"))
    id = ""
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        if kind(c) == KIdentifier
            id = _syntax_ident_leaf(c, src, cp)
        elseif kind(c) == KVar
            id = _syntax_var_string_leaf(c, src, cp)
        elseif kind(c) == KAt
            continue
        elseif kind(c) == KDot
            throw(InternalError("qualified macro_name must use outer dot, not inner dot"))
        else
            throw(InternalError("unresolved macro_name child kind $(kind(c))"))
        end
    end
    isempty(id) && throw(InternalError("unresolved macro_name (empty leaf)"))
    return id
end

"""Qualified module prefix segments for a dotted expression (identifiers only)."""
function _syntax_dot_qualifier_parts(node::GreenNode, src::AbstractString, pos::Int)
    kind(node) == KDot || return String[]
    parts = String[]
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        if kind(c) == KDot
            append!(parts, _syntax_dot_qualifier_parts(c, src, cp))
        elseif kind(c) == KIdentifier
            push!(parts, _syntax_ident_leaf(c, src, cp))
        end
    end
    return parts
end

function _syntax_macrocall_parts(node::GreenNode, src::AbstractString, pos::Int)
    bare = ""
    quals = String[]
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        if kind(c) == KMacroName
            bare = _syntax_macro_name_bare_node(c, src, cp)
        elseif kind(c) == KDot
            for (cc, cpp) in _child_positions(c, cp)[1]
                syntax_is_trivia(cc) && continue
                if kind(cc) == KMacroName
                    bare = _syntax_macro_name_bare_node(cc, src, cpp)
                elseif kind(cc) == KDot
                    append!(quals, _syntax_dot_qualifier_parts(cc, src, cpp))
                elseif kind(cc) == KIdentifier
                    push!(quals, _syntax_ident_leaf(cc, src, cpp))
                end
            end
        end
    end
    return (quals, bare)
end

"""Bare macro name (`eval`, `inbounds`) from a `macrocall` node."""
function syntax_macrocall_name_bare(node::GreenNode, src::AbstractString, pos::Int)
    kind(node) != KMacrocall && return ""
    return _syntax_macrocall_parts(node, src, pos)[2]
end

"""Macro invocation name (`@eval`, `Base.@assume_effects`) from a `macrocall` node."""
function syntax_macrocall_name(node::GreenNode, src::AbstractString, pos::Int)
    kind(node) != KMacrocall && return ""
    quals, bare = _syntax_macrocall_parts(node, src, pos)
    bare == "" && return ""
    isempty(quals) && return "@" * bare
    return join(quals, ".") * ".@" * bare
end

"""Callee leaf name for a call's function position (`eval`, `rethrow`, …)."""
function syntax_expr_callee_leaf(node::GreenNode, src::AbstractString, pos::Int)
    if kind(node) == KIdentifier
        return _syntax_ident_leaf(node, src, pos)
    elseif kind(node) == KVar
        return _syntax_var_string_leaf(node, src, pos)
    elseif kind(node) == KDot
        return syntax_dot_callee_name(node, src, pos)
    end
    return ""
end

"""Qualified callee name for a dotted call (`Core.eval`, `Base.invokelatest`)."""
function syntax_dot_callee_name(node::GreenNode, src::AbstractString, pos::Int)
    kind(node) == KDot || return ""
    parts = String[]
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        if kind(c) == KDot
            append!(parts, _syntax_dot_qualifier_parts(c, src, cp))
        elseif kind(c) == KIdentifier
            push!(parts, _syntax_ident_leaf(c, src, cp))
        elseif kind(c) == KQuote
            push!(parts, _syntax_quote_symbol_leaf(c, src, cp))
        elseif kind(c) == KVar
            push!(parts, _syntax_var_string_leaf(c, src, cp))
        end
    end
    isempty(parts) && return ""
    txt = join(parts, ".")
    occursin("...", txt) && length(parts) >= 2 && return parts[1] * "." * parts[end]
    return txt
end

"""Callee name for a `call` node (`eval`, `Core.eval`, …)."""
function syntax_call_callee_name(node::GreenNode, src::AbstractString, pos::Int)
    kind(node) != KCall && return ""
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        sk = string(kind(c))
        sk in ("()", "inertparen") && continue
        return syntax_expr_callee_leaf(c, src, cp)
    end
    return ""
end

function _macrocall_name(node::GreenNode, src::AbstractString, pos::Int)
    return syntax_macrocall_name_bare(node, src, pos)
end

function _dot_is_qualified_macro_prefix(node::GreenNode, pos::Int)
    kind(node) == KDot || return false
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        kind(c) == KMacroName && return true
    end
    return false
end

"""Argument subtrees of a `macrocall` after its name (`Mod.@m` and `@m`)."""
function syntax_macrocall_arg_nodes(node::GreenNode, pos::Int)
    kind(node) == KMacrocall || return Tuple{GreenNode, Int}[]
    out = Tuple{GreenNode, Int}[]
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        kind(c) == KMacroName && continue
        _dot_is_qualified_macro_prefix(c, cp) && continue
        push!(out, (c, cp))
    end
    return out
end
