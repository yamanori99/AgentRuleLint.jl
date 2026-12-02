struct TryCatchSite
    try_pos::Int
    try_line::Int
    catch_var::Union{Nothing, Symbol}
    catch_body::Union{Nothing, GreenNode}
    catch_body_pos::Int
end

function _catch_binding_name(node::GreenNode, src::AbstractString, pos::Int)
    if kind(node) == KPlaceholder
        return :anonymous
    elseif kind(node) == KIdentifier
        nm = _identifier_name(node, src, pos)
        isempty(nm) && return :anonymous
        return Symbol(nm)
    end
    return nothing
end

function _try_catch_site(node::GreenNode, pos::Int, src::AbstractString)::Union{Nothing, TryCatchSite}
    kind(node) == KTry || return nothing
    catch_node = nothing
    catch_pos = 0
    for (c, p) in _child_positions(node, pos)[1]
        if kind(c) == KCatch
            catch_node = c
            catch_pos = p
        end
    end
    catch_node === nothing && return nothing
    catch_var = nothing
    catch_body = nothing
    catch_body_pos = 0
    for (c, p) in _child_positions(catch_node, catch_pos)[1]
        if kind(c) == KIdentifier || kind(c) == KPlaceholder
            catch_var = _catch_binding_name(c, src, p)
        elseif kind(c) == KBlock
            catch_body = c
            catch_body_pos = p
        end
    end
    catch_body === nothing && return nothing
    try_line = line_number_at_byte(src, pos)
    return TryCatchSite(pos, try_line, catch_var, catch_body, catch_body_pos)
end

function _collect_try_catch_sites(node::GreenNode, pos::Int, src::AbstractString, out::Vector{TryCatchSite})
    site = _try_catch_site(node, pos, src)
    site !== nothing && push!(out, site)
    for (c, p) in _child_positions(node, pos)[1]
        _collect_try_catch_sites(c, p, src, out)
    end
    return nothing
end

function collect_try_catch_sites(tree::GreenNode, src::AbstractString)
    out = TryCatchSite[]
    _collect_try_catch_sites(tree, 1, normalize_source(src), out)
    return out
end

function _block_statements(block::GreenNode, pos::Int)
    out = Tuple{GreenNode, Int}[]
    for (c, p) in _child_positions(block, pos)[1]
        kind(c) in _STMT_TRIVIA_KINDS && continue
        push!(out, (c, p))
    end
    return out
end

function _callee_name(node::GreenNode, src::AbstractString, pos::Int)
    return syntax_call_callee_name(node, src, pos)
end

function _call_first_identifier_arg(node::GreenNode, pos::Int, src::AbstractString)
    kind(node) != KCall && return ""
    saw_paren = false
    for (c, p) in _child_positions(node, pos)[1]
        if kind(c) == KOpenParen
            saw_paren = true
            continue
        end
        if !saw_paren
            continue
        end
        kind(c) == KIdentifier && return _identifier_name(c, src, p)
        kind(c) == KComma && continue
        break
    end
    return ""
end

function _catch_var_type_test(lhs::GreenNode, lpos::Int, src::AbstractString, catch_var::Union{Nothing, Symbol})
    (catch_var === nothing || catch_var == :anonymous) && return false
    vname = String(catch_var)
    infix = _infix_call_operands(lhs, lpos)
    if infix !== nothing
        opname = _node_text_trim(infix[2][1], src, infix[2][2])
        if opname == "isa"
            id = infix[1]
            kind(id[1]) == KIdentifier || return false
            return _identifier_name(id[1], src, id[2]) == vname
        end
    end
    if kind(lhs) == KCall
        cn = _callee_name(lhs, src, lpos)
        if cn == "isa"
            return _call_first_identifier_arg(lhs, lpos, src) == vname
        end
        ids = String[]
        for (c, p) in _child_positions(lhs, lpos)[1]
            kind(c) == KIdentifier && push!(ids, _identifier_name(c, src, p))
        end
        return length(ids) >= 3 && ids[1] == vname && ids[2] == "isa"
    end
    return false
end

function _expr_is_catchvar_isa_value(node::GreenNode, pos::Int, src::AbstractString, catch_var::Union{Nothing, Symbol})
    (catch_var === nothing || catch_var == :anonymous) && return false
    infix = _infix_call_operands(node, pos)
    if infix !== nothing
        opname = _node_text_trim(infix[2][1], src, infix[2][2])
        opname == "isa" || return false
        return _catch_var_type_test(node, pos, src, catch_var)
    end
    kind(node) == KCall || return false
    cn = _callee_name(node, src, pos)
    cn == "isa" || return false
    return _call_first_identifier_arg(node, pos, src) == String(catch_var)
end

function _or_chain_catchvar_isa_rethrow(node::GreenNode, pos::Int, src::AbstractString, catch_var::Union{Nothing, Symbol})
    kind(node) != KOr && return false
    saw_or = false
    lhs = nothing
    lhs_pos = 0
    rhs = nothing
    rhs_pos = 0
    for (c, p) in _child_positions(node, pos)[1]
        if kind(c) == KOr
            saw_or = true
            continue
        end
        syntax_is_trivia(c) && continue
        if !saw_or && lhs === nothing
            lhs = c
            lhs_pos = p
        elseif saw_or && rhs === nothing
            rhs = c
            rhs_pos = p
            break
        end
    end
    (lhs === nothing || rhs === nothing) && return false
    _catch_var_type_test(lhs, lhs_pos, src, catch_var) || return false
    return kind(rhs) == KCall && _callee_leaf_name(rhs, src, rhs_pos) == "rethrow"
end

function _callee_leaf_name(node::GreenNode, src::AbstractString, pos::Int)
    nm = _callee_name(node, src, pos)
    nm == "" && return ""
    parts = split(nm, '.')
    return String(parts[end])
end

function _is_rethrow_or_throw(node::GreenNode, src::AbstractString, pos::Int)
    leaf = _callee_leaf_name(node, src, pos)
    return leaf == "rethrow" || leaf == "throw"
end

function _exit_call_first_arg(node::GreenNode, pos::Int, src::AbstractString)
    kind(node) != KCall && return nothing, 0
    _callee_leaf_name(node, src, pos) == "exit" || return nothing, 0
    saw_paren = false
    for (c, p) in _child_positions(node, pos)[1]
        if kind(c) == KOpenParen
            saw_paren = true
            continue
        end
        !saw_paren && continue
        kind(c) == KComma && continue
        kind(c) == KCloseParen && break
        syntax_is_trivia(c) && continue
        return c, p
    end
    return nothing, 0
end

function _expr_is_exit_nonzero_literal(node::GreenNode, pos::Int, src::AbstractString)
    arg, ap = _exit_call_first_arg(node, pos, src)
    arg === nothing && return false
    kind(arg) == KInteger || return false
    n = tryparse(Int, _node_text_trim(arg, src, ap))
    n === nothing && return false
    return n != 0
end

function _propagating_call(node::GreenNode, src::AbstractString, pos::Int)
    _expr_is_exit_nonzero_literal(node, pos, src) && return true
    return _is_rethrow_or_throw(node, src, pos)
end

function _macrocall_has_exception_kw(node::GreenNode, pos::Int, src::AbstractString)
    for (c, cp) in _child_positions(node, pos)[1]
        kind(c) == KAssign || continue
        for (kc, kp) in _child_positions(c, cp)[1]
            kind(kc) == KIdentifier || continue
            _identifier_name(kc, src, kp) == "exception" && return true
        end
    end
    return false
end

function _macro_is_warn(node::GreenNode, pos::Int, src::AbstractString)
    return kind(node) == KMacrocall && _macrocall_name(node, src, pos) == "warn"
end

function _macro_warn_has_exception_kw(node::GreenNode, pos::Int, src::AbstractString)
    return _macro_is_warn(node, pos, src) && _macrocall_has_exception_kw(node, pos, src)
end

function _stmt_is_warn_only(node::GreenNode, pos::Int, src::AbstractString; warn_counts::Bool)
    if _macro_warn_has_exception_kw(node, pos, src)
        return !warn_counts
    end
    if _macro_is_warn(node, pos, src)
        return !warn_counts
    end
    return false
end

function _stmt_unconditional_return(node::GreenNode)
    return kind(node) == KReturn
end

function _else_block_after_else_keyword(node::GreenNode, pos::Int)
    pending = false
    for (c, p) in _child_positions(node, pos)[1]
        if kind(c) == KElse
            pending = true
            continue
        end
        if pending && kind(c) == KBlock
            return c, p
        end
        pending = false
    end
    return nothing, 0
end

function _is_elseif_clause(node::GreenNode)
    kind(node) != KElseif && return false
    ch = syntax_children(node)
    return ch !== nothing && length(ch) > 1
end

function _elseif_chain_final_else(elseif_node::GreenNode, pos::Int)
    for (c, p) in _child_positions(elseif_node, pos)[1]
        _is_elseif_clause(c) || continue
        return _elseif_chain_final_else(c, p)
    end
    return _else_block_after_else_keyword(elseif_node, pos)
end

function _if_final_else_block(node::GreenNode, pos::Int)
    kind(node) != KIf && return nothing, 0
    for (c, p) in _child_positions(node, pos)[1]
        _is_elseif_clause(c) || continue
        return _elseif_chain_final_else(c, p)
    end
    return _else_block_after_else_keyword(node, pos)
end

function _if_else_propagates(node::GreenNode, pos::Int, src::AbstractString, catch_var::Union{Nothing, Symbol})
    else_block, else_pos = _if_final_else_block(node, pos)
    else_block === nothing && return false
    for (st, sp) in _block_statements(else_block, else_pos)
        _expr_always_propagates(st, sp, src, catch_var) && return true
    end
    return false
end

function _expr_always_propagates(
        node::GreenNode,
        pos::Int,
        src::AbstractString,
        catch_var::Union{Nothing, Symbol},
    )
    if kind(node) == KCall
        return _propagating_call(node, src, pos)
    elseif kind(node) == KOr
        return _or_chain_catchvar_isa_rethrow(node, pos, src, catch_var)
    elseif kind(node) == KIf
        return _if_else_propagates(node, pos, src, catch_var)
    end
    return false
end

function _if_without_else(node::GreenNode, pos::Int)
    kind(node) != KIf && return false
    return _if_final_else_block(node, pos)[1] === nothing
end

function _stmt_acceptable_warn_handling(node::GreenNode, pos::Int, src::AbstractString; warn_counts::Bool)
    return warn_counts && _macro_warn_has_exception_kw(node, pos, src)
end

function _stmt_may_propagate(
        stmt::GreenNode,
        sp::Int,
        src::AbstractString,
        catch_var::Union{Nothing, Symbol},
    )
    return _expr_always_propagates(stmt, sp, src, catch_var)
end

function _catch_body_swallows(
        body::GreenNode,
        pos::Int,
        src::AbstractString,
        catch_var::Union{Nothing, Symbol};
        warn_counts_as_handling::Bool,
    )
    stmts = _block_statements(body, pos)
    isempty(stmts) && return true
    any_non_handling = false
    reachable = true
    for (i, (stmt, sp)) in enumerate(stmts)
        reachable || break
        _stmt_may_propagate(stmt, sp, src, catch_var) && return false
        kind(stmt) == KIf && _if_else_propagates(stmt, sp, src, catch_var) && return false
        _stmt_acceptable_warn_handling(stmt, sp, src; warn_counts = warn_counts_as_handling) && continue
        any_non_handling = true
        if kind(stmt) == KIf && _if_without_else(stmt, sp)
            later_propagates = any(
                j -> _stmt_may_propagate(stmts[j][1], stmts[j][2], src, catch_var),
                (i + 1):length(stmts),
            )
            later_propagates || return true
            continue
        end
        _stmt_is_warn_only(stmt, sp, src; warn_counts = warn_counts_as_handling) && return true
        _stmt_unconditional_return(stmt) && (reachable = false)
    end
    return any_non_handling
end

function catch_var_dodge_name(var::Union{Nothing, Symbol})
    var === nothing && return false
    var == :anonymous && return true
    vs = String(var)
    return vs == "_" || startswith(vs, "_")
end

function catch_swallows_exception(
        body::GreenNode,
        pos::Int,
        src::AbstractString,
        catch_var::Union{Nothing, Symbol};
        warn_counts_as_handling::Bool,
    )
    return _catch_body_swallows(
        body,
        pos,
        src,
        catch_var;
        warn_counts_as_handling = warn_counts_as_handling,
    )
end

function _assign_identifier_lhs_rhs(node::GreenNode, pos::Int, src::AbstractString)
    kind(node) != KAssign && return nothing, nothing, 0
    left = nothing
    right = nothing
    lp = 0
    rp = 0
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        if left === nothing
            left = c
            lp = cp
        else
            right = c
            rp = cp
            break
        end
    end
    left === nothing && return nothing, nothing, 0
    kind(left) != KIdentifier && return nothing, nothing, 0
    sym = Symbol(_identifier_name(left, src, lp))
    right === nothing && return sym, nothing, 0
    return sym, right, rp
end

function _node_covers_byte(node::GreenNode, pos::Int, target::Int)
    pos <= target < pos + span(node) || return false
    pos == target && return true
    for (c, p) in _child_positions(node, pos)[1]
        _node_covers_byte(c, p, target) && return true
    end
    return false
end

function _rhs_is_catch_var(node::GreenNode, pos::Int, src::AbstractString, catch_var::Union{Nothing, Symbol})
    (catch_var === nothing || catch_var == :anonymous) && return false
    kind(node) == KIdentifier || return false
    return _identifier_name(node, src, pos) == String(catch_var)
end

function _catch_returns_catchvar_only(
        body::GreenNode,
        body_pos::Int,
        src::AbstractString,
        catch_var::Union{Nothing, Symbol},
    )
    stmts = _block_statements(body, body_pos)
    length(stmts) == 1 || return false
    stmt, sp = only(stmts)
    (catch_var === nothing || catch_var == :anonymous) && return false
    kind(stmt) == KIdentifier || return false
    return _identifier_name(stmt, src, sp) == String(catch_var)
end

function _catch_returns_isa_value_only(
        body::GreenNode,
        body_pos::Int,
        src::AbstractString,
        catch_var::Union{Nothing, Symbol},
    )
    (catch_var === nothing || catch_var == :anonymous) && return false
    stmts = _block_statements(body, body_pos)
    length(stmts) == 1 || return false
    stmt, sp = only(stmts)
    return _expr_is_catchvar_isa_value(stmt, sp, src, catch_var)
end

function _catch_assigns_catchvar_only(
        body::GreenNode,
        body_pos::Int,
        src::AbstractString,
        catch_var::Union{Nothing, Symbol},
    )
    stmts = _block_statements(body, body_pos)
    length(stmts) == 1 || return nothing
    stmt, sp = only(stmts)
    kind(stmt) != KAssign && return nothing
    sym, rhs, rpos = _assign_identifier_lhs_rhs(stmt, sp, src)
    sym === nothing && return nothing
    rhs === nothing && return nothing
    _rhs_is_catch_var(rhs, rpos, src, catch_var) || return nothing
    return sym
end

function _catch_body_other_than_capture(
        body::GreenNode,
        body_pos::Int,
        src::AbstractString,
        catch_var::Union{Nothing, Symbol},
    )
    stmts = _block_statements(body, body_pos)
    length(stmts) != 1 && return true
    return !(
        _catch_returns_catchvar_only(body, body_pos, src, catch_var) ||
            _catch_assigns_catchvar_only(body, body_pos, src, catch_var) !== nothing ||
            _catch_returns_isa_value_only(body, body_pos, src, catch_var)
    )
end

function _storage_var_for_capture_stmt(
        stmt::GreenNode,
        sp::Int,
        src::AbstractString,
        site::TryCatchSite,
    )
    body = site.catch_body
    body === nothing && return nothing
    _catch_body_other_than_capture(body, site.catch_body_pos, src, site.catch_var) &&
        return nothing
    if kind(stmt) == KAssign
        sym, rhs, _ = _assign_identifier_lhs_rhs(stmt, sp, src)
        sym === nothing && return nothing
        rhs === nothing && return nothing
        kind(rhs) != KTry && return nothing
        _catch_returns_catchvar_only(body, site.catch_body_pos, src, site.catch_var) ||
            _catch_returns_isa_value_only(body, site.catch_body_pos, src, site.catch_var) ||
            return nothing
        return sym
    elseif kind(stmt) == KTry && sp == site.try_pos
        return _catch_assigns_catchvar_only(
            body,
            site.catch_body_pos,
            src,
            site.catch_var,
        )
    end
    return nothing
end

function _nested_block_try_context(
        stmt::GreenNode,
        sp::Int,
        src::AbstractString,
        try_pos::Int,
        site::TryCatchSite,
    )
    for (c, p) in _child_positions(stmt, sp)[1]
        kind(c) == KBlock || continue
        ctx = _try_capture_context_in_block(c, p, src, try_pos, site)
        ctx !== nothing && return ctx
    end
    kind(stmt) == KFunction && return _child_block_try_context(stmt, sp, src, try_pos, site)
    return nothing
end

function _child_block_try_context(
        node::GreenNode,
        pos::Int,
        src::AbstractString,
        try_pos::Int,
        site::TryCatchSite,
    )
    for (c, p) in _child_positions(node, pos)[1]
        kind(c) == KBlock || continue
        return _try_capture_context_in_block(c, p, src, try_pos, site)
    end
    return nothing
end

function _try_capture_context_in_block(
        block::GreenNode,
        block_pos::Int,
        src::AbstractString,
        try_pos::Int,
        site::TryCatchSite,
    )
    stmts = _block_statements(block, block_pos)
    for (i, (st, sp)) in enumerate(stmts)
        _node_covers_byte(st, sp, try_pos) || continue
        inner = _nested_block_try_context(st, sp, src, try_pos, site)
        inner !== nothing && return inner
        storage = _storage_var_for_capture_stmt(st, sp, src, site)
        storage === nothing && continue
        return (; block, block_pos, stmt_idx = i, storage)
    end
    return nothing
end

function _toplevel_stmt_nodes_list(tree::GreenNode)
    out = Tuple{GreenNode, Int}[]
    kind(tree) == KToplevel || return out
    for (c, p) in _child_positions(tree, 1)[1]
        syntax_is_trivia(c) && continue
        push!(out, (c, p))
    end
    return out
end

function _try_capture_context_in_stmt_list(
        stmts::Vector{Tuple{GreenNode, Int}},
        scope_block::GreenNode,
        scope_pos::Int,
        src::AbstractString,
        try_pos::Int,
        site::TryCatchSite,
    )
    for (i, (st, sp)) in enumerate(stmts)
        _node_covers_byte(st, sp, try_pos) || continue
        inner = _nested_block_try_context(st, sp, src, try_pos, site)
        inner !== nothing && return inner
        storage = _storage_var_for_capture_stmt(st, sp, src, site)
        storage === nothing && continue
        return (; block = scope_block, block_pos = scope_pos, stmt_idx = i, storage)
    end
    return nothing
end

function _find_try_capture_context(tree::GreenNode, src::AbstractString, site::TryCatchSite)
    try_pos = site.try_pos
    blocks = Tuple{GreenNode, Int}[]
    stack = Tuple{GreenNode, Int}[(tree, 1)]
    while !isempty(stack)
        node, pos = pop!(stack)
        kind(node) == KBlock && push!(blocks, (node, pos))
        for (c, p) in _child_positions(node, pos)[1]
            push!(stack, (c, p))
        end
    end
    for i in length(blocks):-1:1
        block, block_pos = blocks[i]
        ctx = _try_capture_context_in_block(block, block_pos, src, try_pos, site)
        ctx !== nothing && return ctx
    end
    stmts = _toplevel_stmt_nodes_list(tree)
    isempty(stmts) && return nothing
    return _try_capture_context_in_stmt_list(stmts, tree, 1, src, try_pos, site)
end

function _macro_is_test_assert(node::GreenNode, pos::Int, src::AbstractString)
    kind(node) != KMacrocall && return false
    return _macrocall_name(node, src, pos) == "test"
end

function _lhs_binds_var(lhs::GreenNode, lpos::Int, src::AbstractString, var::Symbol)
    lk = kind(lhs)
    if lk == KIdentifier
        return Symbol(_identifier_name(lhs, src, lpos)) == var
    elseif lk == KColonColon
        for (c, p) in _child_positions(lhs, lpos)[1]
            kind(c) == KIdentifier && return Symbol(_identifier_name(c, src, p)) == var
        end
        return false
    elseif lk == KTuple
        for (c, p) in _child_positions(lhs, lpos)[1]
            kind(c) == KIdentifier && Symbol(_identifier_name(c, src, p)) == var && return true
        end
    end
    return false
end

function _assign_node_binds_var(node::GreenNode, pos::Int, src::AbstractString, var::Symbol)
    kind(node) == KAssign || return false
    lhs = nothing
    lp = 0
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        lhs === nothing || break
        lhs = c
        lp = cp
    end
    lhs === nothing && return false
    return _lhs_binds_var(lhs, lp, src, var)
end

function _local_node_binds_var(node::GreenNode, pos::Int, src::AbstractString, var::Symbol)
    kind(node) != KLocal && return false
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        kind(c) == KAssign && return _assign_node_binds_var(c, cp, src, var)
    end
    return false
end

function _stmt_tree_may_rebind_var(
        node::GreenNode,
        pos::Int,
        src::AbstractString,
        var::Symbol;
        skip_function_bodies::Bool = true,
    )
    if _assign_node_binds_var(node, pos, src, var) ||
            _local_node_binds_var(node, pos, src, var)
        return true
    end
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        skip_function_bodies && kind(c) == KFunction && continue
        kind(c) == KQuote && continue
        kind(c) == KMacrocall && _macrocall_name(c, src, cp) != "test" && continue
        _stmt_tree_may_rebind_var(
            c,
            cp,
            src,
            var;
            skip_function_bodies = false,
        ) && return true
    end
    return false
end

function _identifier_is_field_name(node::GreenNode, pos::Int, parent::GreenNode, ppos::Int)
    kind(parent) != KDot && return false
    first_child = true
    for (c, cp) in _child_positions(parent, ppos)[1]
        syntax_is_trivia(c) && continue
        if first_child
            first_child = false
            continue
        end
        return c === node && cp == pos
    end
    return false
end

function _identifier_is_kwarg_name(node::GreenNode, pos::Int, parent::GreenNode, ppos::Int)
    kind(parent) != KParameters && return false
    for (c, cp) in _child_positions(parent, ppos)[1]
        kind(c) != KAssign && continue
        first_id = true
        for (cc, ccp) in _child_positions(c, cp)[1]
            syntax_is_trivia(cc) && continue
            if first_id && cc === node && ccp == pos
                return true
            end
            first_id = false
        end
    end
    return false
end

function _identifier_is_binding_lhs(
        node::GreenNode,
        pos::Int,
        src::AbstractString,
        parent::GreenNode,
        ppos::Int,
    )
    k = kind(parent)
    if k == KAssign
        for (c, cp) in _child_positions(parent, ppos)[1]
            syntax_is_trivia(c) && continue
            if c === node && cp == pos
                return true
            end
            if kind(c) == KColonColon
                return _lhs_binds_var(c, cp, src, Symbol(_identifier_name(node, src, pos)))
            end
            break
        end
        return _assign_node_binds_var(parent, ppos, src, Symbol(_identifier_name(node, src, pos)))
    elseif k == KColonColon
        for (c, cp) in _child_positions(parent, ppos)[1]
            syntax_is_trivia(c) && continue
            return c === node && cp == pos
        end
    end
    return false
end

function _binding_node_names(node::GreenNode, pos::Int, src::AbstractString)
    out = String[]
    if kind(node) == KGenerator
        for (c, cp) in _child_positions(node, pos)[1]
            syntax_is_trivia(c) && continue
            kind(c) == KIdentifier && push!(out, _identifier_name(c, src, cp))
        end
    elseif kind(node) == KArrow
        parts = _nontrivia_children(node, pos)
        !isempty(parts) || return out
        _collect_pattern_binding_names(parts[1][1], parts[1][2], src, out)
    elseif kind(node) == KDo
        for (c, cp) in _child_positions(node, pos)[1]
            kind(c) == KTuple || continue
            for (cc, cpp) in _child_positions(c, cp)[1]
                kind(cc) == KIdentifier && push!(out, _identifier_name(cc, src, cpp))
            end
            break
        end
    end
    return out
end

function _collect_pattern_binding_names(node::GreenNode, pos::Int, src::AbstractString, out::Vector{String})
    if kind(node) == KIdentifier
        push!(out, _identifier_name(node, src, pos))
        return nothing
    elseif kind(node) == KTuple
        for (c, cp) in _child_positions(node, pos)[1]
            syntax_is_trivia(c) && continue
            _collect_pattern_binding_names(c, cp, src, out)
        end
    end
    return nothing
end

function _generator_binds_name(gen::GreenNode, gen_pos::Int, src::AbstractString, vname::String)
    for (c, cp) in _child_positions(gen, gen_pos)[1]
        syntax_is_trivia(c) && continue
        kind(c) == KIdentifier && return _identifier_name(c, src, cp) == vname
    end
    return false
end

function _expr_has_value_reference_to_var(
        node::GreenNode,
        pos::Int,
        src::AbstractString,
        vname::String,
        parent::Union{GreenNode, Nothing},
        ppos::Int,
        shadowed::Bool,
    )
    if kind(node) == KArrow && vname in _binding_node_names(node, pos, src)
        parts = _nontrivia_children(node, pos)
        length(parts) >= 2 || return false
        return _expr_has_value_reference_to_var(parts[2][1], parts[2][2], src, vname, node, pos, true)
    elseif kind(node) == KGenerator && _generator_binds_name(node, pos, src, vname)
        for (c, cp) in _child_positions(node, pos)[1]
            syntax_is_trivia(c) && continue
            kind(c) == KIteration || continue
            for (ic, icp) in _child_positions(c, cp)[1]
                syntax_is_trivia(ic) && continue
                kind(ic) == KIn && continue
                _expr_has_value_reference_to_var(ic, icp, src, vname, c, cp, true) && return true
            end
        end
        return false
    elseif kind(node) == KComprehension
        for (c, cp) in _child_positions(node, pos)[1]
            kind(c) == KGenerator || continue
            if _generator_binds_name(c, cp, src, vname)
                return false
            end
        end
    elseif kind(node) == KDo && vname in _binding_node_names(node, pos, src)
        for (c, cp) in _child_positions(node, pos)[1]
            kind(c) == KBlock &&
                return _expr_has_value_reference_to_var(c, cp, src, vname, node, pos, true)
        end
        return false
    end
    shadowed && return false
    if kind(node) == KIdentifier
        _identifier_name(node, src, pos) == vname || return false
        parent === nothing && return true
        _identifier_is_field_name(node, pos, parent, ppos) && return false
        _identifier_is_kwarg_name(node, pos, parent, ppos) && return false
        _identifier_is_binding_lhs(node, pos, src, parent, ppos) && return false
        return true
    end
    inner_shadow = false
    if kind(node) == KLet
        bind_block, bind_pos = nothing, 0
        body_blocks = Tuple{GreenNode, Int}[]
        for (c, cp) in _child_positions(node, pos)[1]
            if kind(c) == KBlock
                if bind_block === nothing
                    bind_block, bind_pos = c, cp
                else
                    push!(body_blocks, (c, cp))
                end
            end
        end
        if bind_block !== nothing
            for (st, sp) in _block_statements(bind_block, bind_pos)
                if _stmt_tree_may_rebind_var(st, sp, src, Symbol(vname); skip_function_bodies = true)
                    inner_shadow = true
                    break
                end
            end
        end
        for (b, bp) in body_blocks
            for (c, cp) in _child_positions(b, bp)[1]
                syntax_is_trivia(c) && continue
                _expr_has_value_reference_to_var(
                    c,
                    cp,
                    src,
                    vname,
                    b,
                    bp,
                    inner_shadow,
                ) && return true
            end
        end
        return false
    end
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        kind(c) == KQuote && continue
        _expr_has_value_reference_to_var(c, cp, src, vname, node, pos, shadowed) && return true
    end
    return false
end

function _macro_test_args(node::GreenNode, pos::Int)
    return syntax_macrocall_arg_nodes(node, pos)
end

function _test_macro_effective_condition(arg::GreenNode, ap::Int)
    if kind(arg) == KBlock
        stmts = _block_statements(arg, ap)
        length(stmts) >= 2 || return arg, ap
        return stmts[end]
    end
    return arg, ap
end

function _flatten_disjunction_operands(node::GreenNode, pos::Int, src::AbstractString)
    if kind(node) == KOr
        out = Tuple{GreenNode, Int}[]
        for (c, cp) in _child_positions(node, pos)[1]
            syntax_is_trivia(c) && continue
            if kind(c) == KOr
                length(_nontrivia_children(c, cp)) >= 2 || continue
                append!(out, _flatten_disjunction_operands(c, cp, src))
                continue
            end
            append!(out, _flatten_disjunction_operands(c, cp, src))
        end
        return out
    end
    infix = _infix_call_operands(node, pos)
    if infix !== nothing
        opname = _node_text_trim(infix[2][1], src, infix[2][2])
        if opname in ("||", "|")
            return vcat(
                _flatten_disjunction_operands(infix[1][1], infix[1][2], src),
                _flatten_disjunction_operands(infix[3][1], infix[3][2], src),
            )
        end
    end
    return [(node, pos)]
end

function _disjunction_operands(node::GreenNode, pos::Int, src::AbstractString)
    ops = _flatten_disjunction_operands(node, pos, src)
    length(ops) >= 2 || return nothing
    return ops
end

function _expr_literal_bool_true(node::GreenNode, pos::Int, src::AbstractString)
    kind(node) == KBool || return false
    return _node_text_trim(node, src, pos) == "true"
end

function _expr_negates_literal_false(node::GreenNode, pos::Int, src::AbstractString)
    parts = _nontrivia_children(node, pos)
    length(parts) == 2 || return false
    callee, cp = parts[1]
    kind(callee) == KIdentifier || return false
    _node_text_trim(callee, src, cp) == "!" || return false
    arg, ap = parts[2]
    arg, ap = _unwrap_parentheses(arg, ap)
    kind(arg) == KBool || return false
    return _node_text_trim(arg, src, ap) == "false"
end

function _expr_test_condition_vacuous(node::GreenNode, pos::Int, src::AbstractString)
    node, pos = _unwrap_parentheses(node, pos)
    _expr_negates_literal_false(node, pos, src) && return true
    return classify_vacuous_test_condition(node, src, pos) != TEST_COND_NOT_VACUOUS
end

function _expr_literal_identity_trivial(node::GreenNode, pos::Int, src::AbstractString)
    infix = _infix_call_operands(node, pos)
    infix === nothing && return false
    opname = _node_text_trim(infix[2][1], src, infix[2][2])
    opname == "===" || return false
    return _syntax_trees_structurally_equal(
        infix[1][1],
        infix[1][2],
        infix[3][1],
        infix[3][2],
        src,
    )
end

function _capture_operand_always_true(node::GreenNode, pos::Int, src::AbstractString)
    _expr_literal_bool_true(node, pos, src) && return true
    _expr_test_condition_vacuous(node, pos, src) && return true
    return _expr_literal_identity_trivial(node, pos, src)
end

function _expr_or_disjunction_trivial(node::GreenNode, pos::Int, src::AbstractString)
    ops = _disjunction_operands(node, pos, src)
    ops === nothing && return false
    for (side, sp) in ops
        _capture_operand_always_true(side, sp, src) && return true
    end
    return false
end

function _expr_ternary_trivial(node::GreenNode, pos::Int, src::AbstractString)
    kind(node) != KQuestion && return false
    parts = _nontrivia_children(node, pos)
    length(parts) == 3 || return false
    (_, _), (then_n, then_p), (else_n, else_p) = parts[1], parts[2], parts[3]
    _expr_literal_bool_true(then_n, then_p, src) &&
        _expr_literal_bool_true(else_n, else_p, src) &&
        return true
    _expr_test_condition_vacuous(then_n, then_p, src) && return true
    return _expr_test_condition_vacuous(else_n, else_p, src)
end

function _expr_ifelse_trivial(node::GreenNode, pos::Int, src::AbstractString)
    kind(node) != KCall && return false
    _callee_leaf_name(node, src, pos) == "ifelse" || return false
    args = _call_positional_args(node, pos)
    length(args) >= 4 || return false
    (_, _), (c, cp), (t, tp), (f, fp) = args[1], args[2], args[3], args[4]
    _expr_literal_bool_true(c, cp, src) && return _capture_operand_always_true(t, tp, src)
    _expr_literal_bool_false(c, cp, src) && return _capture_operand_always_true(f, fp, src)
    return _capture_operand_always_true(t, tp, src) && _capture_operand_always_true(f, fp, src)
end

function _test_condition_trivial_for_capture(node::GreenNode, pos::Int, src::AbstractString)
    node, pos = _unwrap_parentheses(node, pos)
    _expr_literal_bool_true(node, pos, src) && return true
    _expr_or_disjunction_trivial(node, pos, src) && return true
    _expr_ternary_trivial(node, pos, src) && return true
    _expr_ifelse_trivial(node, pos, src) && return true
    return _expr_test_condition_vacuous(node, pos, src)
end

function _assign_kw_is_active_true(node::GreenNode, pos::Int, src::AbstractString, key::AbstractString)
    kind(node) == KAssign || return false
    lhs = nothing
    lp = 0
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        if lhs === nothing
            lhs = c
            lp = cp
        end
    end
    lhs === nothing && return false
    kind(lhs) == KIdentifier || return false
    _identifier_name(lhs, src, lp) != key && return false
    rhs = nothing
    rp = 0
    saw_lhs = false
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        if !saw_lhs
            saw_lhs = true
            continue
        end
        rhs = c
        rp = cp
        break
    end
    rhs === nothing && return true
    kind(rhs) == KBool && return _node_text_trim(rhs, src, rp) != "false"
    return true
end

function _macro_test_skip_or_broken(node::GreenNode, pos::Int, src::AbstractString)
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        kind(c) == KMacroName && continue
        _dot_is_qualified_macro_prefix(c, cp) && continue
        if kind(c) == KAssign
            _assign_kw_is_active_true(c, cp, src, "skip") && return true
            _assign_kw_is_active_true(c, cp, src, "broken") && return true
        end
    end
    return false
end

function _test_macro_valid_for_var(node::GreenNode, pos::Int, src::AbstractString, var::Symbol)
    _macro_is_test_assert(node, pos, src) || return false
    _macro_test_skip_or_broken(node, pos, src) && return false
    vname = String(var)
    _stmt_tree_may_rebind_var(node, pos, src, var; skip_function_bodies = false) && return false
    for (arg, ap) in _macro_test_args(node, pos)
        cond, cp = _test_macro_effective_condition(arg, ap)
        _expr_has_value_reference_to_var(cond, cp, src, vname, nothing, 0, false) || continue
        _test_condition_trivial_for_capture(cond, cp, src) && continue
        return true
    end
    return false
end

function _expr_literal_bool_false(node::GreenNode, pos::Int, src::AbstractString)
    kind(node) == KBool || return false
    return _node_text_trim(node, src, pos) == "false"
end

function _block_has_linear_exit(block::GreenNode, pos::Int, src::AbstractString)
    for (st, sp) in _block_statements(block, pos)
        _stmt_breaks_capture_assert_scan(st, sp, src) && return true
    end
    return false
end

function _if_then_else_blocks(node::GreenNode, pos::Int)
    kind(node) != KIf && return nothing, 0, nothing, 0, nothing, 0
    then_block = nothing
    then_pos = 0
    else_block = nothing
    else_pos = 0
    cond = nothing
    cond_pos = 0
    saw_if = false
    for (c, cp) in _child_positions(node, pos)[1]
        if kind(c) == KIf
            saw_if = true
            continue
        end
        syntax_is_trivia(c) && continue
        if !saw_if && cond === nothing && kind(c) != KBlock
            cond = c
            cond_pos = cp
        elseif kind(c) == KBlock && then_block === nothing
            then_block = c
            then_pos = cp
        elseif kind(c) == KBlock && else_block === nothing
            else_block = c
            else_pos = cp
        elseif kind(c) == KElse
            eb, ep = _else_block_after_else_keyword(c, cp)
            if eb !== nothing
                else_block = eb
                else_pos = ep
            end
        end
    end
    return cond, cond_pos, then_block, then_pos, else_block, else_pos
end

function _if_stmt_may_cut_assert_scan(stmt::GreenNode, sp::Int, src::AbstractString)
    cond, cp, then_b, then_p, else_b, else_p = _if_then_else_blocks(stmt, sp)
    then_exits = then_b !== nothing && _block_has_linear_exit(then_b, then_p, src)
    else_exits = else_b !== nothing && _block_has_linear_exit(else_b, else_p, src)
    cond === nothing && return then_exits || else_exits
    _expr_literal_bool_true(cond, cp, src) && return then_exits
    _expr_literal_bool_false(cond, cp, src) && return else_exits
    return then_exits || else_exits
end

function _and_shortcircuit_may_return(node::GreenNode, pos::Int, src::AbstractString)
    if kind(node) == KAnd
        parts = _nontrivia_children(node, pos)
        length(parts) >= 2 || return false
        rhs = parts[end]
        return _stmt_breaks_capture_assert_scan(rhs[1], rhs[2], src)
    end
    infix = _infix_call_operands(node, pos)
    infix === nothing && return false
    opname = _node_text_trim(infix[2][1], src, infix[2][2])
    opname != "&&" && return false
    rhs = infix[3]
    return _stmt_breaks_capture_assert_scan(rhs[1], rhs[2], src)
end

function _stmt_breaks_capture_assert_scan(stmt::GreenNode, sp::Int, src::AbstractString)
    kind(stmt) in (KContinue, KBreak) && return true
    kind(stmt) == KReturn && return true
    if kind(stmt) == KBlock
        stmts = _block_statements(stmt, sp)
        length(stmts) == 1 && return _stmt_breaks_capture_assert_scan(stmts[1][1], stmts[1][2], src)
        return _block_has_linear_exit(stmt, sp, src)
    end
    if kind(stmt) == KIf
        return _if_stmt_may_cut_assert_scan(stmt, sp, src)
    end
    if kind(stmt) == KAnd
        return _and_shortcircuit_may_return(stmt, sp, src)
    end
    if kind(stmt) == KCall
        leaf = _callee_leaf_name(stmt, src, sp)
        leaf in ("throw", "error", "exit") && return true
        return _and_shortcircuit_may_return(stmt, sp, src)
    end
    if kind(stmt) == KParens
        parts = _nontrivia_children(stmt, sp)
        length(parts) == 1 && return _stmt_breaks_capture_assert_scan(parts[1][1], parts[1][2], src)
    end
    return false
end

function _stmt_exhausts_linear_reachability(stmt::GreenNode, sp::Int, src::AbstractString)
    return _stmt_breaks_capture_assert_scan(stmt, sp, src)
end

function _stmt_opaque_before_assert(stmt::GreenNode, sp::Int, src::AbstractString)
    kind(stmt) == KQuote && return true
    if kind(stmt) == KMacrocall
        nm = _macrocall_name(stmt, src, sp)
        return nm != "test"
    end
    return false
end

function _stmt_is_direct_test_assert_on_var(stmt::GreenNode, sp::Int, src::AbstractString, var::Symbol)
    if _test_macro_valid_for_var(stmt, sp, src, var)
        return true
    end
    kind(stmt) != KReturn && return false
    for (c, p) in _child_positions(stmt, sp)[1]
        syntax_is_trivia(c) && continue
        return _test_macro_valid_for_var(c, p, src, var)
    end
    return false
end

function _capture_scope_statements(block::GreenNode, block_pos::Int)
    if kind(block) == KToplevel
        return _toplevel_stmt_nodes_list(block)
    end
    return _block_statements(block, block_pos)
end

function _later_linear_test_asserts_var(
        block::GreenNode,
        block_pos::Int,
        src::AbstractString,
        after_idx::Int,
        var::Symbol,
    )
    reachable = true
    stmts = _capture_scope_statements(block, block_pos)
    for j in (after_idx + 1):length(stmts)
        st, sp = stmts[j]
        reachable || return false
        _stmt_tree_may_rebind_var(st, sp, src, var; skip_function_bodies = true) && return false
        _stmt_opaque_before_assert(st, sp, src) && return false
        _stmt_exhausts_linear_reachability(st, sp, src) && (reachable = false)
        _stmt_is_direct_test_assert_on_var(st, sp, src, var) && return true
    end
    return false
end

function _macrocall_is_test_on_try(
        node::GreenNode,
        pos::Int,
        src::AbstractString,
        try_pos::Int,
    )
    kind(node) != KMacrocall && return false
    _macrocall_name(node, src, pos) == "test" || return false
    for (arg, ap) in _macro_test_args(node, pos)
        _node_covers_byte(arg, ap, try_pos) && return true
    end
    return false
end

function _collect_nodes_covering_byte(node::GreenNode, pos::Int, target::Int, out::Vector{Tuple{GreenNode, Int}})
    _node_covers_byte(node, pos, target) || return nothing
    push!(out, (node, pos))
    for (c, p) in _child_positions(node, pos)[1]
        _collect_nodes_covering_byte(c, p, target, out)
    end
    return nothing
end

function _try_isa_value_in_direct_test_macro(
        tree::GreenNode,
        src::AbstractString,
        site::TryCatchSite,
    )
    body = site.catch_body
    body === nothing && return false
    _catch_returns_isa_value_only(body, site.catch_body_pos, src, site.catch_var) || return false
    covers = Tuple{GreenNode, Int}[]
    _collect_nodes_covering_byte(tree, 1, site.try_pos, covers)
    for (n, p) in covers
        _macrocall_is_test_on_try(n, p, src, site.try_pos) && return true
    end
    return false
end

function captured_exception_test_asserted(tree::GreenNode, src::AbstractString, site::TryCatchSite)
    ctx = _find_try_capture_context(tree, src, site)
    if ctx !== nothing
        return _later_linear_test_asserts_var(ctx.block, ctx.block_pos, src, ctx.stmt_idx, ctx.storage)
    end
    return _try_isa_value_in_direct_test_macro(tree, src, site)
end
