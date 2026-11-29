# Vacuous @test conditions: isa(…, Any), same-expression identity (no eval).

const TEST_COND_EXACT_TRIVIAL = :exact_trivial
const TEST_COND_HEURISTIC_SELF_EQ = :heuristic_self_eq
const TEST_COND_NOT_VACUOUS = :not_vacuous


const _ANY_TYPE_NAMES = ("Any", "Core.Any", "Base.Any")

function _qualified_type_spelling(node::GreenNode, src::AbstractString, pos::Int)
    if kind(node) == KIdentifier
        return _node_text_trim(node, src, pos)
    elseif kind(node) == KDot
        parts = String[]
        for (c, cp) in _child_positions(node, pos)[1]
            syntax_is_trivia(c) && continue
            kind(c) == KIdentifier && push!(parts, _node_text_trim(c, src, cp))
        end
        return join(parts, ".")
    end
    return ""
end

function _type_is_any(node::GreenNode, src::AbstractString, pos::Int)
    return _qualified_type_spelling(node, src, pos) in _ANY_TYPE_NAMES
end

function _nontrivia_children(node::GreenNode, pos::Int)
    out = Tuple{GreenNode, Int}[]
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) || push!(out, (c, cp))
    end
    return out
end

function _call_positional_args(node::GreenNode, pos::Int)
    kind(node) == KCall || return Tuple{GreenNode, Int}[]
    out = Tuple{GreenNode, Int}[]
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        sk = string(kind(c))
        sk in ("()", "inertparen", ",") && continue
        push!(out, (c, cp))
    end
    return out
end

function _infix_call_operands(node::GreenNode, pos::Int)
    kind(node) == KCall || return nothing
    parts = _nontrivia_children(node, pos)
    length(parts) == 3 || return nothing
    return parts
end

function _expr_isa_any_trivial(node::GreenNode, src::AbstractString, pos::Int)
    if string(kind(node)) in (":<:", "<:")
        parts = _nontrivia_children(node, pos)
        length(parts) == 2 || return false
        return _type_is_any(parts[2][1], src, parts[2][2])
    end
    infix = _infix_call_operands(node, pos)
    if infix !== nothing
        (_, _), (op, oppos), (right, rp) = infix[1], infix[2], infix[3]
        opname = _node_text_trim(op, src, oppos)
        if opname == "isa"
            return _type_is_any(right, src, rp)
        end
    end
    call_args = _call_positional_args(node, pos)
    length(call_args) >= 1 || return false
    callee, cp = call_args[1]
    kind(callee) == KIdentifier || return false
    _node_text_trim(callee, src, cp) == "isa" || return false
    length(call_args) >= 2 || return false
    return _type_is_any(call_args[2][1], src, call_args[2][2])
end

function _syntax_tree_contains_call(node::GreenNode, pos::Int)
    if kind(node) == KCall
        !syntax_is_infix_op_call(node) && return true
    end
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        _syntax_tree_contains_call(c, cp) && return true
    end
    return false
end

function _syntax_trees_structurally_equal(
        a::GreenNode,
        ap::Int,
        b::GreenNode,
        bp::Int,
        src::AbstractString,
    )
    kind(a) == kind(b) || return false
    if kind(a) in (KIdentifier, KInteger, KFloat, KBool, KStringLeaf)
        return _node_text_trim(a, src, ap) == _node_text_trim(b, src, bp)
    end
    achild = _nontrivia_children(a, ap)
    bchild = _nontrivia_children(b, bp)
    length(achild) == length(bchild) || return false
    for i in eachindex(achild)
        ca, cap = achild[i]
        cb, cbp = bchild[i]
        _syntax_trees_structurally_equal(ca, cap, cb, cbp, src) || return false
    end
    return true
end

function _expr_plain_identifier(node::GreenNode, src::AbstractString, pos::Int)
    return kind(node) == KIdentifier
end

function _same_expr_triple_identity(opname::AbstractString, node::GreenNode, pos::Int, src::AbstractString)
    infix = _infix_call_operands(node, pos)
    infix === nothing && return false
    opname == _node_text_trim(infix[2][1], src, infix[2][2]) || return false
    left, lp = infix[1]
    right, rp = infix[3]
    _expr_plain_identifier(left, src, lp) || return false
    _expr_plain_identifier(right, src, rp) || return false
    return _syntax_trees_structurally_equal(left, lp, right, rp, src)
end

function _unwrap_parentheses(node::GreenNode, pos::Int)
    while string(kind(node)) in ("()", "inertparen", "parens")
        children = _nontrivia_children(node, pos)
        length(children) == 1 || return (node, pos)
        node, pos = children[1]
    end
    return (node, pos)
end

function _expr_not_same_identity_fold(node::GreenNode, pos::Int, src::AbstractString)
    parts = _nontrivia_children(node, pos)
    length(parts) == 2 || return nothing
    callee, cp = parts[1]
    kind(callee) == KIdentifier || return nothing
    _node_text_trim(callee, src, cp) == "!" || return nothing
    in_node, inpos = parts[2]
    return _unwrap_parentheses(in_node, inpos)
end

function _expr_same_identity_compare_trivial(node::GreenNode, src::AbstractString, pos::Int)
    _same_expr_triple_identity("===", node, pos, src) && return true
    inner = _expr_not_same_identity_fold(node, pos, src)
    inner === nothing && return false
    in_node, inpos = inner
    return _same_expr_triple_identity("!==", in_node, inpos, src)
end

function _expr_is_nan_or_missing(node::GreenNode, src::AbstractString, pos::Int)
    return (
        kind(node) == KIdentifier &&
            _node_text_trim(node, src, pos) in ("NaN", "missing")
    )
end

function _expr_heuristic_self_equality(node::GreenNode, src::AbstractString, pos::Int)
    infix = _infix_call_operands(node, pos)
    if infix !== nothing
        opname = _node_text_trim(infix[2][1], src, infix[2][2])
        if opname in ("==", "≈")
            left, lp = infix[1]
            right, rp = infix[3]
            (_expr_is_nan_or_missing(left, src, lp) || _expr_is_nan_or_missing(right, src, rp)) &&
                return false
            _syntax_tree_contains_call(left, lp) && return false
            _syntax_tree_contains_call(right, rp) && return false
            return _syntax_trees_structurally_equal(left, lp, right, rp, src)
        end
    end
    call_args = _call_positional_args(node, pos)
    length(call_args) == 3 || return false
    callee, cp = call_args[1]
    kind(callee) == KIdentifier || return false
    _node_text_trim(callee, src, cp) == "isequal" || return false
    a1, p1 = call_args[2]
    a2, p2 = call_args[3]
    (_expr_is_nan_or_missing(a1, src, p1) || _expr_is_nan_or_missing(a2, src, p2)) && return false
    _syntax_tree_contains_call(a1, p1) && return false
    _syntax_tree_contains_call(a2, p2) && return false
    return _syntax_trees_structurally_equal(a1, p1, a2, p2, src)
end

function _expr_contains_interpolation(node::GreenNode, pos::Int)
    if kind(node) in (KStringExpr, KCharExpr) && _string_node_interpolated(node, pos)
        return true
    end
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        string(kind(c)) == "\$" && return true
        syntax_interpolation_child(c) && return true
        _expr_contains_interpolation(c, cp) && return true
    end
    return false
end

function classify_vacuous_test_condition(node::GreenNode, src::AbstractString, pos::Int)
    _expr_contains_interpolation(node, pos) && return TEST_COND_NOT_VACUOUS
    _expr_isa_any_trivial(node, src, pos) && return TEST_COND_EXACT_TRIVIAL
    _expr_same_identity_compare_trivial(node, src, pos) && return TEST_COND_EXACT_TRIVIAL
    _expr_heuristic_self_equality(node, src, pos) && return TEST_COND_HEURISTIC_SELF_EQ
    return TEST_COND_NOT_VACUOUS
end
