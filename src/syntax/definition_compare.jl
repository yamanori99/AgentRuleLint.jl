# Top-level definition extraction and alpha-equivalent syntax fingerprints (no eval).

const _DEFINITION_STMT_KINDS = (KFunction, KConst, KMacro)

const _ALPHA_PLACEHOLDER_PREFIX = "§α"

struct ToplevelDefinition
    name::String
    fingerprint::String
    byte_start::Int
    byte_end::Int
end

mutable struct _FingerprintCtx
    scope::Dict{String, String}
    counter::Int
    in_const_root::Bool
end

_FingerprintCtx(in_const_root::Bool) = _FingerprintCtx(Dict{String, String}(), 0, in_const_root)

function _syntax_kind_name(node::GreenNode)
    return string(syntax_kind(node))
end

function _child_nontrivia_index(parent::GreenNode, parent_pos::Int, child::GreenNode)
    idx = 0
    for (c, _) in _child_positions(parent, parent_pos)[1]
        syntax_is_trivia(c) && continue
        idx += 1
        c === child && return idx
    end
    return 0
end

function _def_fingerprint_call_callee_ident(node::GreenNode, src::AbstractString, pos::Int)
    syntax_kind(node) == KCall || return ""
    for (cc, cpp) in _child_positions(node, pos)[1]
        syntax_is_trivia(cc) && continue
        if syntax_kind(cc) == KIdentifier || syntax_kind(cc) == KMacroName
            return String(strip(_node_text(src, cpp, cc)))
        end
        break
    end
    return ""
end

function _definition_stmt_callee_name(node::GreenNode, src::AbstractString, pos::Int)
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        k = syntax_kind(c)
        if k == KCall
            n = _def_fingerprint_call_callee_ident(c, src, cp)
            n != "" && return n
        elseif _syntax_kind_name(c) == "where"
            for (wc, wcp) in _child_positions(c, cp)[1]
                syntax_is_trivia(wc) && continue
                syntax_kind(wc) == KCall || continue
                n = _def_fingerprint_call_callee_ident(wc, src, wcp)
                n != "" && return n
            end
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

function _prebind_where_type_params!(node::GreenNode, pos::Int, src::AbstractString, ctx::_FingerprintCtx)
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        sk = _syntax_kind_name(c)
        if sk == "braces"
            for (bc, bcp) in _child_positions(c, cp)[1]
                syntax_is_trivia(bc) && continue
                syntax_kind(bc) == KIdentifier || continue
                name = String(strip(_node_text(src, bcp, bc)))
                _bind_alpha!(ctx, name)
            end
        elseif syntax_kind(c) == KIdentifier
            name = String(strip(_node_text(src, cp, c)))
            _bind_alpha!(ctx, name)
        end
    end
    return nothing
end

function _prebind_generator_loop_var!(node::GreenNode, pos::Int, src::AbstractString, ctx::_FingerprintCtx)
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        _syntax_kind_name(c) == "iteration" || continue
        for (ic, icp) in _child_positions(c, cp)[1]
            syntax_is_trivia(ic) && continue
            _syntax_kind_name(ic) == "in" || continue
            for (vc, vcp) in _child_positions(ic, icp)[1]
                syntax_is_trivia(vc) && continue
                syntax_kind(vc) == KIdentifier || continue
                _child_nontrivia_index(ic, icp, vc) == 1 || continue
                name = String(strip(_node_text(src, vcp, vc)))
                _bind_alpha!(ctx, name)
            end
        end
    end
    return nothing
end

function _bind_alpha!(ctx::_FingerprintCtx, name::AbstractString)
    name = String(name)
    haskey(ctx.scope, name) && return ctx.scope[name]
    ctx.counter += 1
    ph = _alpha_placeholder(ctx.counter)
    ctx.scope[name] = ph
    return ph
end

function _id_fingerprint_text(name::String, role::Symbol, ctx::_FingerprintCtx)
    role == :literal && return name
    role == :bind && return _bind_alpha!(ctx, name)
    return get(ctx.scope, name, name)
end

function _resolve_identifier_role(
        parent::Union{GreenNode, Nothing},
        parent_pos::Int,
        gparent::Union{GreenNode, Nothing},
        gparent_pos::Int,
        child::GreenNode,
        region::Symbol,
        in_const::Bool,
    )
    parent === nothing && return :ref
    pk = _syntax_kind_name(parent)
    idx = _child_nontrivia_index(parent, parent_pos, child)
    gk = gparent === nothing ? "" : _syntax_kind_name(gparent)

    # Field / property name after `.` (e.g. `cs.path`).
    pk == "." && idx == 2 && return :literal

    # `catch err` binding.
    pk == "catch" && syntax_kind(child) == KIdentifier && return :bind

    # `for x in xs` / comprehension: loop variable in `in`.
    pk == "in" && idx == 1 && return :bind

    # Type parameters in `where {T}`.
    pk == "braces" && gk == "where" && return :bind

    # Destructuring `(u, v) = a` — tuple on the LHS of `=` only.
    if syntax_kind(parent) == KTuple && gk == "=" && gparent !== nothing
        tup_idx = _child_nontrivia_index(gparent, gparent_pos, parent)
        tup_idx == 1 && return :bind
        return :ref
    end

    # Keyword / default names in signatures and at call sites stay literal.
    if pk == "=" || syntax_kind(parent) == KAssign
        idx == 1 || return :ref
        gk == "parameters" && return :literal
        gk == "global" && return :literal
        gk == "call" && return :literal
        syntax_kind(gparent) == KTuple && return :literal
        in_const && return :literal
        return :bind
    end

    pk == "::" && idx == 1 && return :bind

    # Function / macro header call: callee and positional parameters bind.
    if region == :header && pk == "call"
        idx == 1 && syntax_kind(child) == KIdentifier && return :bind
        idx >= 2 && syntax_kind(child) == KIdentifier && return :bind
    end

    return :ref
end

function _fingerprint_emit_identifier!(
        node::GreenNode,
        src::AbstractString,
        pos::Int,
        parts::Vector{String},
        ctx::_FingerprintCtx,
        parent::Union{GreenNode, Nothing},
        parent_pos::Int,
        gparent::Union{GreenNode, Nothing},
        gparent_pos::Int,
        region::Symbol,
        in_const::Bool,
    )
    k = syntax_kind(node)
    k == KIdentifier || k == KMacroName || return nothing
    name = String(strip(_node_text(src, pos, node)))
    role = _resolve_identifier_role(parent, parent_pos, gparent, gparent_pos, node, region, in_const)
    text = _id_fingerprint_text(name, role, ctx)
    push!(parts, string(k))
    push!(parts, text)
    return nothing
end

"""Deterministic fingerprint: alpha-renaming at binding sites and value references only."""
function definition_normalized_fingerprint(node::GreenNode, src::AbstractString, pos::Int)
    ctx = _FingerprintCtx(syntax_kind(node) == KConst)
    parts = String[]
    _definition_fingerprint_walk!(
        node,
        src,
        pos,
        parts,
        ctx,
        nothing,
        0,
        nothing,
        0,
        syntax_kind(node) in (KFunction, KMacro) ? :header : :body,
        ctx.in_const_root,
    )
    return join(parts, '\0')
end

function _definition_fingerprint_walk!(
        node::GreenNode,
        src::AbstractString,
        pos::Int,
        parts::Vector{String},
        ctx::_FingerprintCtx,
        parent::Union{GreenNode, Nothing},
        parent_pos::Int,
        gparent::Union{GreenNode, Nothing},
        gparent_pos::Int,
        region::Symbol,
        in_const::Bool,
    )
    k = syntax_kind(node)
    if k == KIdentifier || k == KMacroName
        return _fingerprint_emit_identifier!(
            node,
            src,
            pos,
            parts,
            ctx,
            parent,
            parent_pos,
            gparent,
            gparent_pos,
            region,
            in_const,
        )
    end

    push!(parts, string(k))
    if syntax_is_leaf(node)
        push!(parts, strip(_node_text(src, pos, node)))
        return nothing
    end

    pk = _syntax_kind_name(node)
    pk == "where" && _prebind_where_type_params!(node, pos, src, ctx)
    pk == "generator" && _prebind_generator_loop_var!(node, pos, src, ctx)

    child_in_const = in_const || k == KConst
    child_region = region
    if k == KFunction || k == KMacro
        for (c, cp) in _child_positions(node, pos)[1]
            syntax_is_trivia(c) && continue
            if syntax_kind(c) == KBlock
                _definition_fingerprint_walk!(
                    c,
                    src,
                    cp,
                    parts,
                    ctx,
                    node,
                    pos,
                    parent,
                    parent_pos,
                    :body,
                    child_in_const,
                )
            else
                _definition_fingerprint_walk!(
                    c,
                    src,
                    cp,
                    parts,
                    ctx,
                    node,
                    pos,
                    parent,
                    parent_pos,
                    :header,
                    child_in_const,
                )
            end
        end
        return nothing
    end

    bind_container = pk == "do" || pk == "->"
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        if bind_container && syntax_kind(c) == KTuple
            for (cc, cpp) in _child_positions(c, cp)[1]
                syntax_is_trivia(cc) && continue
                if syntax_kind(cc) == KIdentifier
                    name = String(strip(_node_text(src, cpp, cc)))
                    ph = _id_fingerprint_text(name, :bind, ctx)
                    push!(parts, string(syntax_kind(cc)))
                    push!(parts, ph)
                else
                    _definition_fingerprint_walk!(
                        cc,
                        src,
                        cpp,
                        parts,
                        ctx,
                        c,
                        cp,
                        node,
                        pos,
                        child_region,
                        child_in_const,
                    )
                end
            end
        else
            _definition_fingerprint_walk!(
                c,
                src,
                cp,
                parts,
                ctx,
                node,
                pos,
                parent,
                parent_pos,
                child_region,
                child_in_const,
            )
        end
    end
    return nothing
end

definition_fingerprint(def::ToplevelDefinition) = def.fingerprint
