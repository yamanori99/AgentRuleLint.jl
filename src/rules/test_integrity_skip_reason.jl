const TEST_INTEGRITY_SKIP_REASON_RULE = "test-integrity-skip-reason"

const _TEST_INTEGRITY_SKIP_REASON_EXPLAIN_DETAIL = """
When `[rules.\"$(TEST_INTEGRITY_SKIP_REASON_RULE)\"]` is not `allow`, requires machine-checkable
reasons on skipped or broken tests: a non-empty literal string for `@test_skip`, and an issue
reference (`#N` or a GitHub issues URL) in a comment on the same line or the line above for
`@test_broken` and for `@test` with `skip=` or `broken=` (when those keywords are not literal
`false`). Rejects `context=` on those macros.
"""

function test_integrity_skip_reason_explain_extra()
    return Dict{Symbol, String}(:detail => strip(_TEST_INTEGRITY_SKIP_REASON_EXPLAIN_DETAIL))
end

function _tir_rule_level(policy::PolicyBundle)
    rule = get(policy.rules, TEST_INTEGRITY_SKIP_REASON_RULE, nothing)
    rule === nothing && return Level.ALLOW
    return rule.level == Level.ALLOW ? Level.ALLOW : rule.level
end

function _tir_rule_spec(policy::PolicyBundle)
    rule = get(policy.rules, TEST_INTEGRITY_SKIP_REASON_RULE, nothing)
    rule === nothing && return ("", "")
    return rule.intent, rule.do_not
end

function _tir_push!(
        diags::Vector{Violation},
        policy::PolicyBundle,
        path::String,
        source::AbstractString,
        byte_start::Int,
        byte_end::Int,
        msg::String,
    )
    lvl = _tir_rule_level(policy)
    lvl == Level.ALLOW && return
    intent, do_not = _tir_rule_spec(policy)
    sp = span_from_byte_range(source, byte_start, byte_end)
    push!(
        diags,
        Violation(
            TEST_INTEGRITY_SKIP_REASON_RULE,
            Origin.AGENTRULELINT,
            lvl,
            path,
            sp,
            sp.start_line,
            "",
            ExpectStatus.NONE,
            false,
            msg,
            intent,
            do_not,
        ),
    )
    return nothing
end

function _tir_eol_comment_text(source::AbstractString, line_no::Int)
    line_no < 1 && return ""
    _, line_text, _ = line_byte_span(source, line_no)
    idx = findfirst('#', line_text)
    idx === nothing && return ""
    cut = idx isa AbstractRange ? first(idx) : idx
    return strip(line_text[(cut + 1):end])
end

function _tir_comment_text_on_or_above(source::AbstractString, line_no::Int)
    parts = String[]
    if line_no >= 2
        txt = _tir_eol_comment_text(source, line_no - 1)
        !isempty(txt) && push!(parts, txt)
    end
    txt = _tir_eol_comment_text(source, line_no)
    !isempty(txt) && push!(parts, txt)
    if line_no >= 2
        upper = get(standalone_comment_lines(source), line_no - 1, "")
        !isempty(upper) && push!(parts, upper)
    end
    return isempty(parts) ? "" : join(parts, "\n")
end

function _tir_comment_has_issue_ref(text::AbstractString)
    isempty(text) && return false
    for line in eachsplit(text, '\n')
        t = strip(line)
        isempty(t) && continue
        occursin(r"#\d+", t) && return true
        occursin(r"^\d+\z", t) && return true
        occursin(r"https?://github\.com/[^/\s]+/[^/\s]+/issues/\d+", t) && return true
    end
    return false
end

function _tir_adjacent_issue_comment(source::AbstractString, line_no::Int)
    return _tir_comment_has_issue_ref(_tir_comment_text_on_or_above(source, line_no))
end

function _tir_read_kw_assign(node::SyntaxTree, cp::Int, src::AbstractString)
    syntax_kind(node) == KAssign || return nothing
    key = ""
    val_node = nothing
    val_pos = 0
    for (d, dp) in _child_positions(node, cp)[1]
        syntax_is_trivia(d) && continue
        if syntax_kind(d) == KIdentifier && isempty(key)
            key = _node_text_trim(d, src, dp)
        elseif val_node === nothing
            val_node = d
            val_pos = dp
        end
    end
    (isempty(key) || val_node === nothing) && return nothing
    return (key, val_node, val_pos)
end

function _tir_collect_kw_assigns!(
        out::Vector{Tuple{String, SyntaxTree, Int}},
        node::SyntaxTree,
        pos::Int,
        src::AbstractString,
    )
    k = syntax_kind(node)
    if k == KParameters
        for (cc, cpp) in _child_positions(node, pos)[1]
            kw = _tir_read_kw_assign(cc, cpp, src)
            kw === nothing && continue
            push!(out, kw)
        end
    elseif k == KAssign
        kw = _tir_read_kw_assign(node, pos, src)
        kw === nothing || push!(out, kw)
    elseif k == KCall
        for (c, cp) in _child_positions(node, pos)[1]
            syntax_is_trivia(c) && continue
            _tir_collect_kw_assigns!(out, c, cp, src)
        end
    end
    return nothing
end

function _tir_kw_assignments(node::SyntaxTree, pos::Int, src::AbstractString)
    out = Tuple{String, SyntaxTree, Int}[]
    syntax_kind(node) == KMacrocall || return out
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_kind(c) == KMacroName && continue
        syntax_is_trivia(c) && continue
        _tir_collect_kw_assigns!(out, c, cp, src)
    end
    return out
end

function _tir_kw_value_is_false(node::SyntaxTree, src::AbstractString, pos::Int)
    syntax_kind(node) == KBool && return _node_text_trim(node, src, pos) == "false"
    return false
end

function _tir_test_kw_needs_issue(key::AbstractString, val_node::SyntaxTree, src::AbstractString, val_pos::Int)
    key == "broken" && return !_tir_kw_value_is_false(val_node, src, val_pos)
    key == "skip" && return !_tir_kw_value_is_false(val_node, src, val_pos)
    return false
end

function _tir_macro_has_context_kw(node::SyntaxTree, pos::Int, src::AbstractString)
    for (key, _, _) in _tir_kw_assignments(node, pos, src)
        key == "context" && return true
    end
    return false
end

function _tir_test_skip_reason_invalid(args::Vector{SyntaxTree}, argpos::Vector{Int}, src::AbstractString)
    isempty(args) && return true
    n1 = args[1]
    p1 = argpos[1]
    syntax_kind(n1) != KStringExpr && return true
    _string_node_interpolated(n1, p1) && return true
    lit = _fold_atom(n1, src, p1, 0, FoldBudget())
    lit === nothing && return true
    return isempty(strip(lit))
end

function _tir_on_macrocall!(
        diags::Vector{Violation},
        policy::PolicyBundle,
        path::String,
        source::AbstractString,
        node::SyntaxTree,
        pos::Int,
        mname::AbstractString,
    )
    mname = String(mname)
    byte_end = pos + syntax_span(node) - 1
    line = line_number_at_byte(source, pos)
    if _tir_macro_has_context_kw(node, pos, source)
        _tir_push!(
            diags,
            policy,
            path,
            source,
            pos,
            byte_end,
            "skip/broken test macros must not use a context= keyword",
        )
    end
    if mname == "test_skip"
        args, argpos = _macrocall_args(node, pos)
        _tir_test_skip_reason_invalid(args, argpos, source) && _tir_push!(
            diags,
            policy,
            path,
            source,
            pos,
            byte_end,
            "@test_skip requires a non-empty literal reason string as its first argument",
        )
    elseif mname == "test_broken"
        _tir_adjacent_issue_comment(source, line) || _tir_push!(
            diags,
            policy,
            path,
            source,
            pos,
            byte_end,
            "@test_broken requires an issue reference (#N or GitHub issues URL) in a comment on this line or the line above",
        )
    elseif mname == "test"
        for (key, val_node, val_pos) in _tir_kw_assignments(node, pos, source)
            _tir_test_kw_needs_issue(key, val_node, source, val_pos) || continue
            _tir_adjacent_issue_comment(source, line) && continue
            if key == "skip"
                _tir_push!(
                    diags,
                    policy,
                    path,
                    source,
                    pos,
                    byte_end,
                    "@test with skip= requires an issue reference (#N or GitHub issues URL) in a comment on this line or the line above",
                )
            else
                _tir_push!(
                    diags,
                    policy,
                    path,
                    source,
                    pos,
                    byte_end,
                    "@test with broken= requires an issue reference (#N or GitHub issues URL) in a comment on this line or the line above",
                )
            end
        end
    end
    return nothing
end

function _tir_walk_node!(
        diags::Vector{Violation},
        policy::PolicyBundle,
        path::String,
        source::AbstractString,
        node::SyntaxTree,
        pos::Int,
    )
    if syntax_kind(node) == KMacrocall
        mname = _ti_macrocall_name(node, source, pos)
        mname in ("test", "test_skip", "test_broken") &&
            _tir_on_macrocall!(diags, policy, path, source, node, pos, mname)
    end
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) || _tir_walk_node!(diags, policy, path, source, c, cp)
    end
    return nothing
end

function _file_test_integrity_skip_reason(fc::FileContext, policy::PolicyBundle)
    path = fc.parsed.path
    !_under_test_tree(path) && return Violation[]
    !julia_source_path(path) && return Violation[]
    source = fc.parsed.normalized
    tree = fc.tree
    tree === nothing && return Violation[]
    diags = Violation[]
    _tir_walk_node!(diags, policy, path, source, tree, 1)
    return diags
end

function run_test_integrity_skip_reason(
        ::AbstractString,
        contexts::Vector{FileContext},
        policy::PolicyBundle,
    )
    _tir_rule_level(policy) == Level.ALLOW && return Violation[]
    diags = Violation[]
    for fc in contexts
        append!(diags, _file_test_integrity_skip_reason(fc, policy))
    end
    return diags
end

const TEST_INTEGRITY_SKIP_REASON_RULE_DEF = RuleDef(
    TEST_INTEGRITY_SKIP_REASON_RULE,
    Origin.AGENTRULELINT,
    Level.ALLOW,
    "Require machine-checkable reasons on skipped or broken tests (opt-in).",
    "Use vague skip literals, omit issue references, or rely on context= instead of an issue comment.",
    "Add a machine-checkable skip reason that references an issue or ticket.",
    "skip or broken test without a machine-checkable reason",
    RuleClassification.PER_ROW,
    Dict{Symbol, String}(),
    "test_integrity_skip_reason.jl",
    "test_test_integrity.jl",
    (
        "test/corpus/test_integrity_hits_skip_reason.jl",
        "test/corpus/test_integrity_fp_skip_reason.jl",
    ),
)
