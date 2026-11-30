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

function _callee_name(node::GreenNode, pos::Int, src::AbstractString)
    kind(node) != KCall && return ""
    for (c, _) in _child_positions(node, pos)[1]
        kind(c) == KIdentifier && return _identifier_name(c, src, pos)
    end
    return ""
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
    if kind(lhs) == KCall
        cn = _callee_name(lhs, lpos, src)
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
    return kind(rhs) == KCall && _callee_name(rhs, rhs_pos, src) == "rethrow"
end

function _is_rethrow_or_throw(node::GreenNode, pos::Int, src::AbstractString)
    nm = _callee_name(node, pos, src)
    return nm == "rethrow" || nm == "throw"
end

function _propagating_call(node::GreenNode, pos::Int, src::AbstractString)
    return _is_rethrow_or_throw(node, pos, src)
end

function _macrocall_name(node::GreenNode, pos::Int, src::AbstractString)
    kind(node) != KMacrocall && return ""
    for (c, p) in _child_positions(node, pos)[1]
        kind(c) == KMacroName || continue
        for (cc, cp) in _child_positions(c, p)[1]
            kind(cc) == KIdentifier && return _identifier_name(cc, src, cp)
        end
    end
    return ""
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
    return kind(node) == KMacrocall && _macrocall_name(node, pos, src) == "warn"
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
        return _propagating_call(node, pos, src)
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
            _catch_assigns_catchvar_only(body, body_pos, src, catch_var) !== nothing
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
    return nothing
end

function _macro_is_test_assert(node::GreenNode, pos::Int, src::AbstractString)
    kind(node) != KMacrocall && return false
    return _macrocall_name(node, pos, src) == "test"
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
        kind(c) == KMacrocall && _macrocall_name(c, cp, src) != "test" && continue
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

function _expr_has_value_reference_to_var(
        node::GreenNode,
        pos::Int,
        src::AbstractString,
        vname::String,
        parent::Union{GreenNode, Nothing},
        ppos::Int,
        shadowed::Bool,
    )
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
    saw_name = false
    out = Tuple{GreenNode, Int}[]
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        if !saw_name && kind(c) == KMacroName
            saw_name = true
            continue
        end
        saw_name && push!(out, (c, cp))
    end
    return out
end

function _test_macro_effective_condition(arg::GreenNode, ap::Int)
    if kind(arg) == KBlock
        stmts = _block_statements(arg, ap)
        length(stmts) >= 2 || return arg, ap
        return stmts[end]
    end
    return arg, ap
end

function _kor_chain_operands(node::GreenNode, pos::Int)
    kind(node) == KOr || return nothing
    out = Tuple{GreenNode, Int}[]
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        kind(c) == KOr && continue
        push!(out, (c, cp))
    end
    length(out) == 2 && return out
    return nothing
end

function _disjunction_operands(node::GreenNode, pos::Int, src::AbstractString)
    kor = _kor_chain_operands(node, pos)
    kor !== nothing && return kor
    infix = _infix_call_operands(node, pos)
    infix === nothing && return nothing
    opname = _node_text_trim(infix[2][1], src, infix[2][2])
    opname == "||" || return nothing
    return (infix[1], infix[3])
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

function _expr_or_disjunction_trivial(node::GreenNode, pos::Int, src::AbstractString)
    ops = _disjunction_operands(node, pos, src)
    ops === nothing && return false
    for (side, sp) in ops
        _expr_literal_bool_true(side, sp, src) && return true
        _expr_test_condition_vacuous(side, sp, src) && return true
    end
    return false
end

function _test_condition_trivial_for_capture(node::GreenNode, pos::Int, src::AbstractString)
    node, pos = _unwrap_parentheses(node, pos)
    _expr_literal_bool_true(node, pos, src) && return true
    _expr_or_disjunction_trivial(node, pos, src) && return true
    return _expr_test_condition_vacuous(node, pos, src)
end

function _test_macro_valid_for_var(node::GreenNode, pos::Int, src::AbstractString, var::Symbol)
    _macro_is_test_assert(node, pos, src) || return false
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

function _stmt_exhausts_linear_reachability(stmt::GreenNode, sp::Int, src::AbstractString)
    kind(stmt) == KReturn && return true
    if kind(stmt) == KCall
        nm = _callee_name(stmt, sp, src)
        return nm == "throw" || nm == "error"
    end
    return false
end

function _stmt_opaque_before_assert(stmt::GreenNode, sp::Int, src::AbstractString)
    kind(stmt) == KQuote && return true
    if kind(stmt) == KMacrocall
        nm = _macrocall_name(stmt, sp, src)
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

function _later_linear_test_asserts_var(
        block::GreenNode,
        block_pos::Int,
        src::AbstractString,
        after_idx::Int,
        var::Symbol,
    )
    reachable = true
    stmts = _block_statements(block, block_pos)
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

function captured_exception_test_asserted(tree::GreenNode, src::AbstractString, site::TryCatchSite)
    ctx = _find_try_capture_context(tree, src, site)
    ctx === nothing && return false
    return _later_linear_test_asserts_var(ctx.block, ctx.block_pos, src, ctx.stmt_idx, ctx.storage)
end
