# Static value folding for @test conditions (no eval). Extends string folding only where needed.

const _FOLD_TEST_MAX_DEPTH = 32

const FoldedTestValue = Union{Bool, Int, Float64, String}

const TEST_FOLD_TRIVIAL = :trivial_true
const TEST_FOLD_NOT_TRIVIAL = :not_trivial
const TEST_FOLD_BUDGET = :budget_exceeded
const TestFoldConst = Union{FoldedTestValue, typeof(TEST_FOLD_BUDGET)}

function _fold_test_budget!(budget::FoldBudget)
    return _fold_budget!(budget)
end

function _node_text_trim(node::GreenNode, src::AbstractString, pos::Int)
    return strip(_node_text(src, pos, node))
end

function _parse_bool_text(txt::AbstractString)
    t = strip(txt)
    t == "true" && return true
    t == "false" && return false
    return nothing
end

function _parse_int_node(node::GreenNode, src::AbstractString, pos::Int)
    kind(node) == KInteger || return nothing
    txt = _node_text_trim(node, src, pos)
    m = match(r"^-?\d+$", txt)
    m === nothing && return nothing
    return parse(Int, txt)
end

function _parse_float_node(node::GreenNode, src::AbstractString, pos::Int)
    kind(node) == KFloat || return nothing
    txt = _node_text_trim(node, src, pos)
    return tryparse(Float64, txt)
end

function _is_eq_op(node::GreenNode, src::AbstractString, pos::Int)
    return kind(node) == KIdentifier && _node_text_trim(node, src, pos) == "=="
end

function _infix_op_text(node::GreenNode, src::AbstractString, pos::Int)
    return kind(node) == KIdentifier ? _node_text_trim(node, src, pos) : ""
end

function _fold_literal_relation(op::AbstractString, l::FoldedTestValue, r::FoldedTestValue)
    op == "==" && return l == r
    op == "!=" && return l != r
    op == "===" && return l == r
    op == "!==" && return l != r
    if op == "<"
        l isa Int && r isa Int && return l < r
        l isa String && r isa String && return l < r
    elseif op == "<="
        l isa Int && r isa Int && return l <= r
        l isa String && r isa String && return l <= r
    elseif op == ">"
        l isa Int && r isa Int && return l > r
        l isa String && r isa String && return l > r
    elseif op == ">="
        l isa Int && r isa Int && return l >= r
        l isa String && r isa String && return l >= r
    end
    return nothing
end

function _try_fold_test_value(
        node::GreenNode,
        src::AbstractString,
        pos::Int,
        depth::Int,
        budget::FoldBudget,
        consts::Dict{String, TestFoldConst},
    )::Union{Nothing, FoldedTestValue}
    _fold_test_budget!(budget)
    depth > _FOLD_TEST_MAX_DEPTH && throw(FoldBudgetExceeded(budget.limit))

    if kind(node) == KBool || (syntax_is_leaf(node) && kind(node) == KBool)
        b = _parse_bool_text(_node_text_trim(node, src, pos))
        return b
    elseif kind(node) == KInteger
        return _parse_int_node(node, src, pos)
    elseif kind(node) == KFloat
        return _parse_float_node(node, src, pos)
    elseif kind(node) == KStringExpr || kind(node) == KCharExpr
        v = _fold_atom(node, src, pos, depth, budget)
        return v
    elseif kind(node) == KIdentifier
        name = _node_text_trim(node, src, pos)
        entry = get(consts, name, nothing)
        entry === nothing && return nothing
        entry === TEST_FOLD_BUDGET && throw(FoldBudgetExceeded(budget.limit))
        return entry::FoldedTestValue
    end

    if kind(node) == KCall
        kids, _ = _child_positions(node, pos)
        args = Tuple{GreenNode, Int}[]
        for (c, cp) in kids
            syntax_is_trivia(c) && continue
            push!(args, (c, cp))
        end
        if length(args) == 2
            (cal, cpos), (arg, apos) = args
            if kind(cal) == KIdentifier && _node_text_trim(cal, src, cpos) == "!"
                v = _try_fold_test_value(arg, src, apos, depth + 1, budget, consts)
                return v isa Bool ? !v : nothing
            end
        end
        length(args) == 3 || return nothing
        (left, lp), (op, oppos), (right, rp) = args
        opname = _infix_op_text(op, src, oppos)
        isempty(opname) && return nothing
        l = _try_fold_test_value(left, src, lp, depth + 1, budget, consts)
        r = _try_fold_test_value(right, src, rp, depth + 1, budget, consts)
        if opname == "=="
            l === nothing && r === nothing && return nothing
            l === r && return true
            (l === nothing || r === nothing) && return nothing
            rel = _fold_literal_relation("==", l, r)
            return rel
        elseif opname != ""
            (l === nothing || r === nothing) && return nothing
            rel = _fold_literal_relation(opname, l, r)
            return rel
        end
        return nothing
    end

    if kind(node) == KComparison
        parts = Tuple{GreenNode, Int}[]
        for (c, cp) in _child_positions(node, pos)[1]
            syntax_is_trivia(c) && continue
            push!(parts, (c, cp))
        end
        length(parts) ≥ 3 || return nothing
        isodd(length(parts)) || return nothing
        nvals = (length(parts) + 1) ÷ 2
        vals = Vector{FoldedTestValue}(undef, nvals)
        for i in 1:nvals
            c, cp = parts[2 * i - 1]
            v = _try_fold_test_value(c, src, cp, depth + 1, budget, consts)
            v === nothing && return nothing
            vals[i] = v
        end
        for i in 1:(nvals - 1)
            op, oppos = parts[2 * i]
            opname = _infix_op_text(op, src, oppos)
            opname in ("==", "<", "<=", ">", ">=", "!=", "===", "!==") || return nothing
        end
        for i in 1:(nvals - 1)
            op, oppos = parts[2 * i]
            opname = _infix_op_text(op, src, oppos)
            rel = _fold_literal_relation(opname, vals[i], vals[i + 1])
            rel === nothing && return nothing
            rel || return false
        end
        return true
    end

    if syntax_is_infix_op_call(node)
        kids, _ = _child_positions(node, pos)
        args = Tuple{GreenNode, Int}[]
        for (c, cp) in kids
            syntax_is_trivia(c) && continue
            push!(args, (c, cp))
        end
        length(args) == 3 || return nothing
        (left, lp), (op, oppos), (right, rp) = args
        _is_eq_op(op, src, oppos) || return nothing
        l = _try_fold_test_value(left, src, lp, depth + 1, budget, consts)
        r = _try_fold_test_value(right, src, rp, depth + 1, budget, consts)
        (l === nothing || r === nothing) && return nothing
        return l == r
    end

    return nothing
end

function test_condition_fold_result(
        node::GreenNode,
        src::AbstractString,
        pos::Int,
        consts::Dict{String, TestFoldConst},
    )::Symbol
    budget = FoldBudget()
    try
        v = _try_fold_test_value(node, src, pos, 0, budget, consts)
        return v === true ? TEST_FOLD_TRIVIAL : TEST_FOLD_NOT_TRIVIAL
    catch err
        _fold_budget_exceeded(err) && return TEST_FOLD_BUDGET
        rethrow()
    end
end

function collect_toplevel_const_bindings(
        tree::GreenNode,
        src::AbstractString,
    )::Dict{String, TestFoldConst}
    consts = Dict{String, TestFoldConst}()
    budget = FoldBudget()
    for (node, pos) in _toplevel_stmt_nodes(tree)
        kind(node) == KConst || continue
        bind = _const_binding_pair(node, src, pos)
        bind === nothing && continue
        name, val_node, val_pos = bind
        try
            v = _try_fold_test_value(val_node, src, val_pos, 0, budget, consts)
            v === nothing && continue
            consts[name] = v
        catch err
            if _fold_budget_exceeded(err)
                consts[name] = TEST_FOLD_BUDGET
            else
                rethrow()
            end
        end
    end
    return consts
end

function _toplevel_stmt_nodes(tree::GreenNode)
    out = Tuple{GreenNode, Int}[]
    kind(tree) == KToplevel || return out
    for (c, p) in _child_positions(tree, 1)[1]
        syntax_is_trivia(c) && continue
        push!(out, (c, p))
    end
    return out
end

function _const_binding_pair(node::GreenNode, src::AbstractString, pos::Int)
    kind(node) == KConst || return nothing
    for (c, cp) in _child_positions(node, pos)[1]
        kind(c) == KAssign || continue
        left = nothing
        right = nothing
        lp = 0
        rp = 0
        for (cc, cpp) in _child_positions(c, cp)[1]
            syntax_is_trivia(cc) && continue
            if left === nothing
                left = cc
                lp = cpp
            else
                right = cc
                rp = cpp
                break
            end
        end
        left === nothing && return nothing
        right === nothing && return nothing
        kind(left) == KIdentifier || return nothing
        name = _node_text_trim(left, src, lp)
        return (name, right, rp)
    end
    return nothing
end
