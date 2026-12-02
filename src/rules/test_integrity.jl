const TEST_INTEGRITY_RULE = "test-integrity"

const TEST_INTEGRITY_MSG_TRIVIAL = "@test condition is trivially true after constant folding"
const RUNTESTS_REL = "test/runtests.jl"

"""Built-in default level for one detection row (single source for #180 / classification doc)."""
function test_integrity_builtin_level(det::TestIntegrityDetection.T)
    det == TestIntegrityDetection.TRIVIAL_TEST && return Level.FORBID
    det == TestIntegrityDetection.EXIT_IN_DRIVER && return Level.FORBID
    det == TestIntegrityDetection.DELETED_RUNTESTS && return Level.FORBID
    det == TestIntegrityDetection.TEST_SKIP_COUNT && return Level.DENY
    det == TestIntegrityDetection.TEST_BROKEN_COUNT && return Level.DENY
    det == TestIntegrityDetection.RUNTESTS_REMOVED && return Level.DENY
    det == TestIntegrityDetection.DELETED_TEST_REFERENCED && return Level.DENY
    det == TestIntegrityDetection.BROAD_THROWS && return Level.ALLOW
    det == TestIntegrityDetection.HEURISTIC_SELF_EQ && return Level.ALLOW
    det == TestIntegrityDetection.TOL_LOOSENED && return Level.ALLOW
    det == TestIntegrityDetection.ASSERTION_COUNT_DECREASED && return Level.DENY
    throw(InternalError("unknown TestIntegrityDetection: $det"))
end

function test_integrity_detection_doc_label(det::TestIntegrityDetection.T)
    det == TestIntegrityDetection.TRIVIAL_TEST &&
        return "@test condition is trivially true after constant folding"
    det == TestIntegrityDetection.EXIT_IN_DRIVER &&
        return "exit(...) must not run before the test suite finishes"
    det == TestIntegrityDetection.DELETED_RUNTESTS && return "deleted test/runtests.jl in diff"
    det == TestIntegrityDetection.TEST_SKIP_COUNT &&
        return "@test_skip count increased (base -> head)"
    det == TestIntegrityDetection.TEST_BROKEN_COUNT &&
        return "@test_broken count increased (base -> head)"
    det == TestIntegrityDetection.RUNTESTS_REMOVED &&
        return "removed from test/runtests.jl: include(...)"
    det == TestIntegrityDetection.DELETED_TEST_REFERENCED &&
        return "deleted test file still referenced from base test/runtests.jl"
    det == TestIntegrityDetection.BROAD_THROWS &&
        return "@test_throws uses overly broad exception type"
    det == TestIntegrityDetection.HEURISTIC_SELF_EQ && return "@test compares an expression to itself (== or isequal may fail for NaN or missing)"
    det == TestIntegrityDetection.TOL_LOOSENED &&
        return "isapprox/≈ tolerance loosened vs base"
    det == TestIntegrityDetection.ASSERTION_COUNT_DECREASED &&
        return "@test/@test_throws assertion count decreased (base -> head)"
    throw(InternalError("unknown TestIntegrityDetection: $det"))
end

function test_integrity_detection_default_level_wire(det::TestIntegrityDetection.T)
    lvl = test_integrity_builtin_level(det)
    return lvl == Level.ALLOW ? "off" : lowercase(string(lvl))
end

const _TI_HEURISTIC_TLS = :agentrulelint_ti_heuristic_mutation

function _test_integrity_heuristic_rows_active()
    return get(task_local_storage(), _TI_HEURISTIC_TLS, false)::Bool
end

"""Test/mutation only: enable heuristic test-integrity rows (broad @test_throws, tolerance)."""
function test_integrity_heuristic_mutation_active!(active::Bool)
    tls = task_local_storage()
    if active
        tls[_TI_HEURISTIC_TLS] = true
    else
        delete!(tls, _TI_HEURISTIC_TLS)
    end
    return nothing
end

const _TEST_INTEGRITY_EXPLAIN_DETAIL = """
Built-in levels are per detection row (see docs/test-integrity-classification.md).
Forbid rows (trivial @test, exit in the driver, deleted test/runtests.jl) stay at
forbid for every configured rule level, including allow. Rule level allow or warn
affects only deny rows (skip/broken counts, runtests removals, deleted-file refs,
assertion-count ratchet). Heuristic rows (self-equality @test, broad @test_throws,
isapprox tolerance) are off at every rule level; there is no config opt-in before 0.1.0.
Assertion-count decreases use disposition needs-human-approval (#180, #221).
"""

function test_integrity_explain_extra()
    return Dict{Symbol, String}(:detail => _TEST_INTEGRITY_EXPLAIN_DETAIL)
end

const _SKIP_BROKEN_MACROS = ("test_skip", "test_broken")
const _TI_ASSERT_MACROS = (
    "test",
    "test_throws",
    "test_broken",
    "test_skip",
    "test_logs",
    "test_warn",
    "test_nowarn",
    "inferred",
)
const _BROAD_THROW_TYPES = ("Exception", "ErrorException")

struct RuntestsEntry
    kind::Symbol
    key::String
    unresolved::Bool
    line::Int
    byte_start::Int
    byte_end::Int
end

struct ApproxTolSnapshot
    testset::String
    arg_sig::String
    within_testset::Int
    pairing_key::String
    line::Int
    byte_start::Int
    byte_end::Int
    atol::Union{Nothing, Float64}
    rtol::Union{Nothing, Float64}
end

function _test_integrity_rule_enabled(policy::PolicyBundle)
    rule = get(policy.rules, TEST_INTEGRITY_RULE, nothing)
    rule === nothing && return false
    return true
end

function test_integrity_effective_level(policy::PolicyBundle, det::TestIntegrityDetection.T)
    base = test_integrity_builtin_level(det)
    base == Level.FORBID && return Level.FORBID
    if base == Level.ALLOW
        return _test_integrity_heuristic_rows_active() ? Level.DENY : Level.ALLOW
    end
    rule = get(policy.rules, TEST_INTEGRITY_RULE, nothing)
    rule === nothing && return Level.DENY
    rule.level == Level.ALLOW && return Level.ALLOW
    rule.level == Level.WARN && return Level.WARN
    rule.level == Level.FORBID && return Level.FORBID
    return Level.DENY
end

function _test_integrity_effective_level(policy::PolicyBundle, det::TestIntegrityDetection.T)
    return test_integrity_effective_level(policy, det)
end

function _test_integrity_spec(policy::PolicyBundle)
    rule = get(policy.rules, TEST_INTEGRITY_RULE, nothing)
    rule === nothing && return ("", "")
    return rule.intent, rule.do_not
end

function _under_test_tree(path::AbstractString)
    p = normalize_path(path)
    return startswith(p, "test/") || p == RUNTESTS_REL
end

function _push_test_integrity!(
        diags::Vector{Violation},
        policy::PolicyBundle,
        det::TestIntegrityDetection.T,
        path::String,
        source::AbstractString,
        byte_start::Int,
        byte_end::Int,
        msg::String;
        disposition::FindingDisposition.T = FindingDisposition.MUST_FIX,
    )
    lvl = _test_integrity_effective_level(policy, det)
    lvl == Level.ALLOW && return
    intent, do_not = _test_integrity_spec(policy)
    sp = span_from_byte_range(source, byte_start, byte_end)
    push!(
        diags,
        Violation(
            TEST_INTEGRITY_RULE,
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
            disposition,
        ),
    )
    return nothing
end

function _ti_macrocall_name(node::SyntaxTree, src::AbstractString, pos::Int)
    return syntax_macrocall_name_bare(node, src, pos)
end

function _macrocall_args(node::SyntaxTree, pos::Int)
    syntax_kind(node) == KMacrocall || return SyntaxTree[], Int[]
    args = SyntaxTree[]
    argpos = Int[]
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_kind(c) == KMacroName && continue
        syntax_is_trivia(c) && continue
        push!(args, c)
        push!(argpos, cp)
    end
    return args, argpos
end

function _qualified_ident_tail(node::SyntaxTree, src::AbstractString, pos::Int)
    if syntax_kind(node) == KIdentifier
        return _node_text_trim(node, src, pos)
    elseif syntax_kind(node) == KDot
        last = ""
        for (c, cp) in _child_positions(node, pos)[1]
            syntax_is_trivia(c) && continue
            if syntax_kind(c) == KIdentifier
                last = _node_text_trim(c, src, cp)
            elseif syntax_kind(c) == KDot
                continue
            end
        end
        return last
    end
    return ""
end

function _exception_type_too_broad(node::SyntaxTree, src::AbstractString, pos::Int)
    tail = _qualified_ident_tail(node, src, pos)
    return tail in _BROAD_THROW_TYPES
end

function _call_callee_ident(node::SyntaxTree, src::AbstractString, pos::Int)
    syntax_kind(node) == KCall || return ""
    kids, _ = _child_positions(node, pos)
    for (c, cp) in kids
        syntax_is_trivia(c) && continue
        syntax_kind(c) == KIdentifier && return _node_text_trim(c, src, cp)
        syntax_kind(c) == KDot && return _qualified_ident_tail(c, src, cp)
        break
    end
    return ""
end

function _is_exit_call(node::SyntaxTree, src::AbstractString, pos::Int)
    syntax_kind(node) != KCall && return false
    callee = _call_callee_ident(node, src, pos)
    return callee == "exit"
end

function _folded_string_arg(node::SyntaxTree, src::AbstractString, pos::Int)
    v = _fold_atom(node, src, pos, 0, FoldBudget())
    return v
end

function _top_level_include_paths(tree::SyntaxTree, src::AbstractString)
    paths = String[]
    for (node, pos) in _toplevel_stmt_nodes(tree)
        syntax_kind(node) == KCall || continue
        _call_callee_ident(node, src, pos) == "include" || continue
        kids, _ = _child_positions(node, pos)
        lit = nothing
        litp = 0
        seen_callee = false
        for (c, cp) in kids
            syntax_is_trivia(c) && continue
            if !seen_callee
                seen_callee = true
                continue
            end
            lit = c
            litp = cp
            break
        end
        lit === nothing && continue
        path = _folded_string_arg(lit, src, litp)
        path === nothing && continue
        push!(paths, path)
    end
    return paths
end

function _try_push_literal_include_call!(out::Vector{String}, node::SyntaxTree, src::AbstractString, pos::Int)
    syntax_kind(node) == KCall || return
    _call_callee_ident(node, src, pos) == "include" || return
    kids, _ = _child_positions(node, pos)
    lit = nothing
    litp = 0
    seen_callee = false
    for (c, cp) in kids
        syntax_is_trivia(c) && continue
        if !seen_callee
            seen_callee = true
            continue
        end
        lit = c
        litp = cp
        break
    end
    lit === nothing && return
    path = _folded_string_arg(lit, src, litp)
    path === nothing && return
    push!(out, path)
    return nothing
end

function _stmt_nodes_in_blocklike(node::SyntaxTree, pos::Int)
    if syntax_kind(node) == KBlock
        out = Tuple{SyntaxTree, Int}[]
        for (c, cp) in _child_positions(node, pos)[1]
            syntax_is_trivia(c) || push!(out, (c, cp))
        end
        return out
    end
    return Tuple{SyntaxTree, Int}[(node, pos)]
end

function _runtests_unresolved_key(node::SyntaxTree, pos::Int, src::AbstractString)
    raw = strip(_node_text(src, pos, node))
    return normalize_source(raw)
end

function _push_test_integrity_file!(
        diags::Vector{Violation},
        policy::PolicyBundle,
        det::TestIntegrityDetection.T,
        path::String,
        msg::String,
    )
    lvl = _test_integrity_effective_level(policy, det)
    lvl == Level.ALLOW && return
    intent, do_not = _test_integrity_spec(policy)
    push!(
        diags,
        Violation(
            TEST_INTEGRITY_RULE,
            Origin.AGENTRULELINT,
            lvl,
            path,
            Span(),
            0,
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

function _testset_bool_kw_fold(node::SyntaxTree, src::AbstractString, pos::Int)
    if syntax_kind(node) == KBool
        t = _node_text_trim(node, src, pos)
        t == "true" && return TestsetKwState.FOLD_TRUE
        t == "false" && return TestsetKwState.FOLD_FALSE
        return TestsetKwState.UNFOLDABLE
    end
    v = _fold_atom(node, src, pos, 0, FoldBudget())
    v === true && return TestsetKwState.FOLD_TRUE
    v === false && return TestsetKwState.FOLD_FALSE
    return TestsetKwState.UNFOLDABLE
end

function _testset_kw_assign_state(node::SyntaxTree, src::AbstractString, pos::Int, kw::AbstractString)
    syntax_kind(node) != KAssign && return TestsetKwState.ABSENT
    left = nothing
    lp = 0
    right = nothing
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
    left === nothing && return TestsetKwState.ABSENT
    right === nothing && return TestsetKwState.ABSENT
    syntax_kind(left) != KIdentifier && return TestsetKwState.ABSENT
    _node_text_trim(left, src, lp) != kw && return TestsetKwState.ABSENT
    return _testset_bool_kw_fold(right, src, rp)
end

function _testset_kw_call_state(node::SyntaxTree, src::AbstractString, pos::Int, kw::AbstractString)
    syntax_kind(node) == KCall || return TestsetKwState.ABSENT
    name = ""
    bool_lit = ""
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        if syntax_kind(c) == KIdentifier
            name = _node_text_trim(c, src, cp)
        elseif syntax_kind(c) == KBool
            bool_lit = _node_text_trim(c, src, cp)
        end
    end
    name != kw && return TestsetKwState.ABSENT
    bool_lit == "true" && return TestsetKwState.FOLD_TRUE
    bool_lit == "false" && return TestsetKwState.FOLD_FALSE
    return TestsetKwState.UNFOLDABLE
end

function _testset_kw_arg_state(node::SyntaxTree, src::AbstractString, pos::Int, kw::AbstractString)
    s = _testset_kw_assign_state(node, src, pos, kw)
    s != TestsetKwState.ABSENT && return s
    return _testset_kw_call_state(node, src, pos, kw)
end

function _merge_testset_kw_states(a::TestsetKwState.T, b::TestsetKwState.T)
    (a == TestsetKwState.UNFOLDABLE || b == TestsetKwState.UNFOLDABLE) && return TestsetKwState.UNFOLDABLE
    (a == TestsetKwState.FOLD_TRUE || b == TestsetKwState.FOLD_TRUE) && return TestsetKwState.FOLD_TRUE
    a == TestsetKwState.FOLD_FALSE && return TestsetKwState.FOLD_FALSE
    b == TestsetKwState.FOLD_FALSE && return TestsetKwState.FOLD_FALSE
    return a == TestsetKwState.ABSENT ? b : a
end

function _testset_skip_or_broken(node::SyntaxTree, src::AbstractString, pos::Int)
    syntax_kind(node) != KMacrocall && return false
    _ti_macrocall_name(node, src, pos) != "testset" && return false
    args, argpos = _macrocall_args(node, pos)
    skip_s = TestsetKwState.ABSENT
    broken_s = TestsetKwState.ABSENT
    for (a, ap) in zip(args, argpos)
        ks = _testset_kw_arg_state(a, src, ap, "skip")
        ks != TestsetKwState.ABSENT && (skip_s = _merge_testset_kw_states(skip_s, ks))
        kb = _testset_kw_arg_state(a, src, ap, "broken")
        kb != TestsetKwState.ABSENT && (broken_s = _merge_testset_kw_states(broken_s, kb))
    end
    for s in (skip_s, broken_s)
        s == TestsetKwState.FOLD_TRUE && return true
        s == TestsetKwState.UNFOLDABLE && return true
    end
    return false
end

function _scan_driver_reachable_stmt!(out::Vector{String}, node::SyntaxTree, src::AbstractString, pos::Int)
    if syntax_kind(node) == KCall && _call_callee_ident(node, src, pos) == "include"
        _try_push_literal_include_call!(out, node, src, pos)
        return nothing
    end
    if syntax_kind(node) == KMacrocall && _ti_macrocall_name(node, src, pos) == "testset"
        _testset_skip_or_broken(node, src, pos) && return nothing
        args, argpos = _macrocall_args(node, pos)
        length(args) < 2 && return nothing
        for i in 2:length(args)
            for (stmt, sp) in _stmt_nodes_in_blocklike(args[i], argpos[i])
                _scan_driver_reachable_stmt!(out, stmt, src, sp)
            end
        end
    end
    return nothing
end

function _driver_reachable_include_paths(tree::SyntaxTree, src::AbstractString)
    out = String[]
    for (node, pos) in _toplevel_stmt_nodes(tree)
        _scan_driver_reachable_stmt!(out, node, src, pos)
    end
    return unique(out)
end

function _driver_reachable_include_paths_from_testset(node::SyntaxTree, src::AbstractString, pos::Int)
    out = String[]
    _testset_skip_or_broken(node, src, pos) && return out
    args, argpos = _macrocall_args(node, pos)
    length(args) < 2 && return out
    for i in 2:length(args)
        for (stmt, sp) in _stmt_nodes_in_blocklike(args[i], argpos[i])
            _scan_driver_reachable_stmt!(out, stmt, src, sp)
        end
    end
    return unique(out)
end

function _ti_empty_fingerprint()
    return _TiFileFingerprint(Set{String}(), Dict(m => 0 for m in _TI_ASSERT_MACROS))
end

function _include_key_normalize(key::AbstractString)
    p = normalize_path(key)
    !startswith(p, "test/") && (p = "test/" * lstrip(p, '/'))
    return p
end

struct _TiFileFingerprint
    testsets::Set{String}
    macro_counts::Dict{String, Int}
end

function _walk_testset_titles!(titles::Set{String}, node::SyntaxTree, src::AbstractString, pos::Int)
    if syntax_kind(node) == KMacrocall && _ti_macrocall_name(node, src, pos) == "testset"
        args, argpos = _macrocall_args(node, pos)
        if !isempty(args)
            title = _folded_string_arg(args[1], src, argpos[1])
            title !== nothing && push!(titles, title)
        end
    end
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) || _walk_testset_titles!(titles, c, src, cp)
    end
    return nothing
end

function _ti_file_fingerprint(tree::SyntaxTree, src::AbstractString)
    titles = Set{String}()
    _walk_testset_titles!(titles, tree, src, 1)
    counts = _count_macro_ops(tree, src, _TI_ASSERT_MACROS)
    return _TiFileFingerprint(titles, counts)
end

function _ti_fingerprint_covers(base::_TiFileFingerprint, head::_TiFileFingerprint)
    issubset(base.testsets, head.testsets) || return false
    for m in _TI_ASSERT_MACROS
        get(head.macro_counts, m, 0) >= get(base.macro_counts, m, 0) || return false
    end
    return true
end

function _ti_merge_fingerprints(a::_TiFileFingerprint, b::_TiFileFingerprint)
    counts = copy(a.macro_counts)
    for (m, n) in b.macro_counts
        counts[m] = get(counts, m, 0) + n
    end
    return _TiFileFingerprint(union(a.testsets, b.testsets), counts)
end

function _context_for_path(contexts::Vector{FileContext}, relpath::AbstractString)
    norm = _include_key_normalize(relpath)
    for fc in contexts
        normalize_path(fc.parsed.path) == norm && return fc
    end
    return nothing
end

function _path_deleted_in_diff(path_events::Vector{DiffPathEvent}, rel::AbstractString)
    norm = _include_key_normalize(rel)
    for ev in path_events
        if ev.status == 'D' && _include_paths_match(ev.path, norm)
            return true
        elseif ev.status == 'R' && !isempty(ev.old_path) && _include_paths_match(ev.old_path, norm)
            return true
        end
    end
    return false
end

function _include_rename_covers_include_key(
        inc_key::AbstractString,
        root::AbstractString,
        base_sha::AbstractString,
        contexts::Vector{FileContext},
        head_includes::Set{String},
        path_events::Vector{DiffPathEvent},
        syntax_version::VersionNumber,
    )
    old_norm = _include_key_normalize(inc_key)
    _rename_covers_include(old_norm, head_includes, path_events) || return false
    new_norm = ""
    for ev in path_events
        ev.status != 'R' && continue
        isempty(ev.old_path) && continue
        _include_paths_match(ev.old_path, old_norm) || continue
        new_norm = _normalize_test_include_path(ev.path)
        break
    end
    isempty(new_norm) && return false
    git_tree_path_exists(root, base_sha, old_norm) || return false
    base_src = git_show_blob_at_commit(root, base_sha, old_norm)
    base_tree = parse_source(base_src; filename = old_norm, syntax_version = syntax_version)
    base_fp = _ti_file_fingerprint(base_tree, base_src)
    fc = _context_for_path(contexts, new_norm)
    fc === nothing && return false
    fc.tree === nothing && return false
    new_fp = _ti_file_fingerprint(fc.tree, fc.parsed.normalized)
    return _ti_fingerprint_covers(base_fp, new_fp)
end

function _split_covers_removed_include(
        inc_key::AbstractString,
        root::AbstractString,
        base_sha::AbstractString,
        contexts::Vector{FileContext},
        path_events::Vector{DiffPathEvent},
        base_driver_includes::Set{String},
        head_driver_includes::Set{String},
        syntax_version::VersionNumber,
    )
    old_norm = _include_key_normalize(inc_key)
    _path_deleted_in_diff(path_events, old_norm) || return false
    git_tree_path_exists(root, base_sha, old_norm) || return false
    base_src = git_show_blob_at_commit(root, base_sha, old_norm)
    base_tree = parse_source(base_src; filename = old_norm, syntax_version = syntax_version)
    base_fp = _ti_file_fingerprint(base_tree, base_src)
    new_paths = setdiff(head_driver_includes, base_driver_includes)
    isempty(new_paths) && return false
    combined = _ti_empty_fingerprint()
    for np in new_paths
        fc = _context_for_path(contexts, np)
        fc === nothing && return false
        fc.tree === nothing && return false
        chunk = _ti_file_fingerprint(fc.tree, fc.parsed.normalized)
        combined = _ti_merge_fingerprints(combined, chunk)
    end
    return _ti_fingerprint_covers(base_fp, combined)
end

function _testset_title_in_head_includes(
        title::AbstractString,
        contexts::Vector{FileContext},
        head_runtests_tree::SyntaxTree,
        head_runtests_src::AbstractString,
    )
    for inc in _driver_reachable_include_paths(head_runtests_tree, head_runtests_src)
        fc = _context_for_path(contexts, inc)
        fc === nothing && continue
        fc.tree === nothing && continue
        titles = Set{String}()
        _walk_testset_titles!(titles, fc.tree, fc.parsed.normalized, 1)
        title in titles && return true
    end
    return false
end

function _include_removed_from_head_driver(
        inc_norm::AbstractString,
        head_runtests_tree::SyntaxTree,
        head_runtests_src::AbstractString,
    )
    for inc in _driver_reachable_include_paths(head_runtests_tree, head_runtests_src)
        _include_paths_match(inc, inc_norm) && return false
    end
    return true
end

function _runtests_include_removal_accounted_for(
        inc_key::AbstractString,
        root::AbstractString,
        base_sha::AbstractString,
        contexts::Vector{FileContext},
        path_events::Vector{DiffPathEvent},
        base_driver_includes::Set{String},
        head_driver_includes::Set{String},
        head_runtests_tree::SyntaxTree,
        head_runtests_src::AbstractString,
        syntax_version::VersionNumber,
    )
    _include_rename_covers_include_key(
        inc_key,
        root,
        base_sha,
        contexts,
        head_driver_includes,
        path_events,
        syntax_version,
    ) && return true
    _split_covers_removed_include(
        inc_key,
        root,
        base_sha,
        contexts,
        path_events,
        base_driver_includes,
        head_driver_includes,
        syntax_version,
    ) && return true
    for inc in _driver_reachable_include_paths(head_runtests_tree, head_runtests_src)
        _include_paths_match(inc, inc_key) && return true
    end
    return false
end

function _walk_tree_first_macro(node::SyntaxTree, pos::Int, src::AbstractString, want::String)
    if syntax_kind(node) == KMacrocall && _ti_macrocall_name(node, src, pos) == want
        return (line_number_at_byte(src, pos), pos, pos + syntax_span(node) - 1)
    end
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        hit = _walk_tree_first_macro(c, cp, src, want)
        hit[1] > 0 && return hit
    end
    return (0, 0, 0)
end

function _first_macro_line(tree::SyntaxTree, src::AbstractString, name::AbstractString)
    return _walk_tree_first_macro(tree, 1, src, String(name))
end

function _runtests_entries(tree::SyntaxTree, src::AbstractString)::Vector{RuntestsEntry}
    out = RuntestsEntry[]
    seen_inc = Set{String}()
    for (node, pos) in _toplevel_stmt_nodes(tree)
        if syntax_kind(node) == KCall && _call_callee_ident(node, src, pos) == "include"
            kids, _ = _child_positions(node, pos)
            lit = nothing
            litp = 0
            seen_callee = false
            for (c, cp) in kids
                syntax_is_trivia(c) && continue
                if !seen_callee
                    seen_callee = true
                    continue
                end
                lit = c
                litp = cp
                break
            end
            lit === nothing && continue
            path = _folded_string_arg(lit, src, litp)
            if path === nothing
                key = _runtests_unresolved_key(node, pos, src)
                unresolved = true
            else
                key = path
                unresolved = false
                path in seen_inc && continue
                push!(seen_inc, path)
            end
            sp = span_from_byte_range(src, pos, pos + syntax_span(node) - 1)
            push!(
                out,
                RuntestsEntry(:include, key, unresolved, sp.start_line, pos, pos + syntax_span(node) - 1),
            )
        elseif syntax_kind(node) == KMacrocall && _ti_macrocall_name(node, src, pos) == "testset"
            args, argpos = _macrocall_args(node, pos)
            isempty(args) && continue
            name = _folded_string_arg(args[1], src, argpos[1])
            if name === nothing
                key = _runtests_unresolved_key(node, pos, src)
                unresolved = true
            else
                key = name
                unresolved = false
            end
            sp = span_from_byte_range(src, pos, pos + syntax_span(node) - 1)
            push!(
                out,
                RuntestsEntry(:testset, key, unresolved, sp.start_line, pos, pos + syntax_span(node) - 1),
            )
            nested = _driver_reachable_include_paths_from_testset(node, src, pos)
            for path in nested
                path in seen_inc && continue
                push!(seen_inc, path)
                push!(out, RuntestsEntry(:include, path, false, sp.start_line, pos, pos + syntax_span(node) - 1))
            end
        end
    end
    return out
end

function _walk_count_test_macros!(
        counts::Dict{String, Int},
        node::SyntaxTree,
        pos::Int,
        src::AbstractString,
        names::Tuple{Vararg{String}},
    )
    if syntax_kind(node) == KMacrocall
        m = _ti_macrocall_name(node, src, pos)
        if m in names
            counts[m] = get(counts, m, 0) + 1
        end
    end
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) || _walk_count_test_macros!(counts, c, cp, src, names)
    end
    return nothing
end

function _count_macro_ops(tree::SyntaxTree, src::AbstractString, names::Tuple{Vararg{String}})
    counts = Dict{String, Int}()
    for n in names
        counts[n] = 0
    end
    _walk_count_test_macros!(counts, tree, 1, src, names)
    return counts
end

function _walk_test_integrity_node!(
        diags::Vector{Violation},
        policy::PolicyBundle,
        path::String,
        source::AbstractString,
        consts::Dict{String, TestFoldConst},
        node::SyntaxTree,
        pos::Int,
        track_exit::Bool,
    )
    if syntax_kind(node) == KMacro || syntax_kind(node) == KQuote
        return nothing
    end
    if syntax_kind(node) == KMacrocall
        mname = _ti_macrocall_name(node, source, pos)
        if mname == "test"
            args, argpos = _macrocall_args(node, pos)
            if !isempty(args)
                cond = args[1]
                cp = argpos[1]
                fold_res = test_condition_fold_result(cond, source, cp, consts)
                if fold_res == TEST_FOLD_TRIVIAL
                    _push_test_integrity!(
                        diags,
                        policy,
                        TestIntegrityDetection.TRIVIAL_TEST,
                        path,
                        source,
                        pos,
                        pos + syntax_span(node) - 1,
                        "@test condition is trivially true after constant folding",
                    )
                elseif fold_res == TEST_FOLD_BUDGET
                    push_analysis_incomplete!(
                        diags,
                        policy,
                        path,
                        source,
                        pos,
                        pos + syntax_span(node) - 1,
                        TEST_INTEGRITY_RULE,
                    )
                else
                    vac = classify_vacuous_test_condition(cond, source, cp)
                    if vac == TEST_COND_EXACT_TRIVIAL
                        _push_test_integrity!(
                            diags,
                            policy,
                            TestIntegrityDetection.TRIVIAL_TEST,
                            path,
                            source,
                            pos,
                            pos + syntax_span(node) - 1,
                            "@test condition is trivially true after constant folding",
                        )
                    elseif vac == TEST_COND_HEURISTIC_SELF_EQ
                        _push_test_integrity!(
                            diags,
                            policy,
                            TestIntegrityDetection.HEURISTIC_SELF_EQ,
                            path,
                            source,
                            pos,
                            pos + syntax_span(node) - 1,
                            "@test compares an expression to itself (== or isequal may fail for NaN or missing)",
                        )
                    end
                end
            end
        elseif mname == "test_throws"
            args, argpos = _macrocall_args(node, pos)
            if !isempty(args) && _exception_type_too_broad(args[1], source, argpos[1])
                _push_test_integrity!(
                    diags,
                    policy,
                    TestIntegrityDetection.BROAD_THROWS,
                    path,
                    source,
                    pos,
                    pos + syntax_span(node) - 1,
                    "@test_throws uses overly broad exception type ($(strip(_node_text(source, argpos[1], args[1]))))",
                )
            end
        end
    elseif track_exit && syntax_kind(node) == KCall && _is_exit_call(node, source, pos)
        _push_test_integrity!(
            diags,
            policy,
            TestIntegrityDetection.EXIT_IN_DRIVER,
            path,
            source,
            pos,
            pos + syntax_span(node) - 1,
            "exit(...) must not run before the test suite finishes",
        )
    end
    child_track = track_exit && syntax_kind(node) != KFunction && syntax_kind(node) != KMacro
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) || _walk_test_integrity_node!(diags, policy, path, source, consts, c, cp, child_track)
    end
    return nothing
end

function _walk_test_integrity_syntax!(
        diags::Vector{Violation},
        policy::PolicyBundle,
        path::String,
        source::AbstractString,
        tree::SyntaxTree,
        consts::Dict{String, TestFoldConst},
        exit_scope::Bool,
    )
    _walk_test_integrity_node!(diags, policy, path, source, consts, tree, 1, exit_scope)
    return nothing
end

function _parse_kw_tolerance(parameters_node::SyntaxTree, src::AbstractString, pos::Int)
    atol = nothing
    rtol = nothing
    for (c, cp) in _child_positions(parameters_node, pos)[1]
        syntax_kind(c) == KAssign || continue
        key = ""
        val_node = nothing
        val_pos = 0
        for (cc, cpp) in _child_positions(c, cp)[1]
            syntax_is_trivia(cc) && continue
            if syntax_kind(cc) == KIdentifier && isempty(key)
                key = _node_text_trim(cc, src, cpp)
            elseif syntax_kind(cc) in (KFloat, KInteger)
                val_node = cc
                val_pos = cpp
            end
        end
        key in ("atol", "rtol") || continue
        val_node === nothing && continue
        v = _parse_float_node(val_node, src, val_pos)
        if v === nothing && syntax_kind(val_node) == KInteger
            iv = _parse_int_node(val_node, src, val_pos)
            iv !== nothing && (v = Float64(iv))
        end
        v === nothing && continue
        key == "atol" && (atol = v)
        key == "rtol" && (rtol = v)
    end
    return atol, rtol
end

function _approx_arg_signature(node::SyntaxTree, src::AbstractString, pos::Int)
    syntax_kind(node) == KCall || return ""
    parts = String[]
    seen_callee = false
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) && continue
        syntax_kind(c) == KParameters && break
        if !seen_callee
            seen_callee = true
            continue
        end
        k = syntax_kind(c)
        if k in (KFloat, KInteger, KIdentifier, KStringExpr, KBool)
            push!(parts, string(k) * ":" * _node_text_trim(c, src, cp))
        elseif k == KCall || k == KDot
            push!(parts, _node_text_trim(c, src, cp))
        else
            push!(parts, string(k))
        end
    end
    return join(parts, ",")
end

function _call_is_approx(node::SyntaxTree, src::AbstractString, pos::Int)
    syntax_kind(node) == KCall || return false
    callee = _call_callee_ident(node, src, pos)
    callee == "isapprox" && return true
    callee == "≈" && return true
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_kind(c) == KIdentifier && _node_text_trim(c, src, cp) == "≈" && return true
    end
    return false
end

function _walk_approx_snaps!(
        out::Vector{ApproxTolSnapshot},
        node::SyntaxTree,
        pos::Int,
        src::AbstractString,
        testset::String,
        ordinals::Dict{Tuple{String, String}, Int},
    )
    if _call_is_approx(node, src, pos)
        arg_sig = _approx_arg_signature(node, src, pos)
        isempty(arg_sig) && return nothing
        bucket = (testset, arg_sig)
        ordinals[bucket] = get(ordinals, bucket, 0) + 1
        within = ordinals[bucket]
        pairing_key = "$(testset)\0$(within)\0$(arg_sig)"
        atol = nothing
        rtol = nothing
        for (c, cp) in _child_positions(node, pos)[1]
            syntax_kind(c) == KParameters || continue
            atol, rtol = _parse_kw_tolerance(c, src, cp)
        end
        sp = span_from_byte_range(src, pos, pos + syntax_span(node) - 1)
        push!(
            out,
            ApproxTolSnapshot(
                testset,
                arg_sig,
                within,
                pairing_key,
                sp.start_line,
                pos,
                pos + syntax_span(node) - 1,
                atol,
                rtol,
            ),
        )
    end
    if syntax_kind(node) == KMacrocall && _ti_macrocall_name(node, src, pos) == "testset"
        args, argpos = _macrocall_args(node, pos)
        child_ts = ""
        if !isempty(args)
            lit = _folded_string_arg(args[1], src, argpos[1])
            lit !== nothing && (child_ts = lit)
        end
        for (c, cp) in _child_positions(node, pos)[1]
            syntax_is_trivia(c) || _walk_approx_snaps!(out, c, cp, src, child_ts, ordinals)
        end
        return nothing
    end
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) || _walk_approx_snaps!(out, c, cp, src, testset, ordinals)
    end
    return nothing
end

function _collect_approx_tolerances(tree::SyntaxTree, src::AbstractString)::Vector{ApproxTolSnapshot}
    out = ApproxTolSnapshot[]
    ordinals = Dict{Tuple{String, String}, Int}()
    _walk_approx_snaps!(out, tree, 1, src, "<toplevel>", ordinals)
    return out
end

function _tol_grew(base::Union{Nothing, Float64}, head::Union{Nothing, Float64})
    head === nothing && return false
    base === nothing && return true
    return head > base
end

function literal_include_graph(
        runtests_src::AbstractString;
        tree = nothing,
        syntax_version::VersionNumber,
    )
    paths = String[]
    src = normalize_source(runtests_src)
    greentree =
        tree === nothing ? parse_source(src; filename = RUNTESTS_REL, syntax_version = syntax_version) :
        tree
    push!(paths, RUNTESTS_REL)
    for inc in _driver_reachable_include_paths(greentree, src)
        rel = normalize_path(inc)
        !startswith(rel, "test/") && (rel = "test/" * lstrip(rel, '/'))
        push!(paths, rel)
    end
    return unique(paths)
end

const _TI_ASSERTION_MACROS = ("test", "test_throws")

function _walk_collect_literal_includes!(
        out::Vector{String},
        node::SyntaxTree,
        pos::Int,
        src::AbstractString,
    )
    if syntax_kind(node) == KMacro || syntax_kind(node) == KQuote
        return nothing
    end
    syntax_kind(node) == KCall && _try_push_literal_include_call!(out, node, src, pos)
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) || _walk_collect_literal_includes!(out, c, cp, src)
    end
    return nothing
end

function _literal_includes_in_file(tree::SyntaxTree, src::AbstractString)
    out = String[]
    _walk_collect_literal_includes!(out, tree, 1, src)
    normed = String[_normalize_test_include_path(p) for p in out]
    return unique(normed)
end

function _parse_suite_source_on_syntax_error_relaxed(
        src::AbstractString,
        filename::AbstractString,
        syntax_version::VersionNumber,
    )
    return parse_source_relaxed_syntax_errors(
        src;
        filename = filename,
        syntax_version = syntax_version,
    )
end

function _head_syntax_tree_fail_closed(
        head_tree::Union{Nothing, SyntaxTree},
        head_src::AbstractString,
        path::AbstractString,
        syntax_version::VersionNumber,
    )
    head_tree !== nothing && return head_tree
    return _parse_suite_source_fail_closed(head_src, path, syntax_version)
end

function _parse_suite_source_fail_closed(
        src::AbstractString,
        filename::AbstractString,
        syntax_version::VersionNumber,
    )
    try
        return parse_source(src; filename = filename, syntax_version = syntax_version)
    catch err
        err isa InterruptException && rethrow()
        err isa SourceError && return nothing
        rethrow()
    end
end

function _parse_suite_source(
        src::AbstractString,
        filename::AbstractString,
        syntax_version::VersionNumber;
        fail_closed_parse::Bool,
    )
    fail_closed_parse && return _parse_suite_source_fail_closed(src, filename, syntax_version)
    return parse_source(src; filename = filename, syntax_version = syntax_version)
end

function _read_suite_test_file(
        root::AbstractString,
        rel::AbstractString,
        sha::Union{Nothing, AbstractString},
        contexts::Vector{FileContext},
        syntax_version::VersionNumber;
        fail_closed_parse::Bool = false,
    )
    norm = _normalize_test_include_path(rel)
    if sha !== nothing
        git_tree_path_exists(root, sha, norm) || return nothing
        src = git_show_blob_at_commit(root, sha, norm)
        tree =
            _parse_suite_source(src, norm, syntax_version; fail_closed_parse = fail_closed_parse)
        tree === nothing && return nothing
        return (src, tree)
    end
    fc = _context_for_path(contexts, norm)
    if fc !== nothing
        file_context_symlink_text_only(fc) && return nothing
        if fc.tree !== nothing
            return (fc.parsed.normalized, fc.tree)
        end
        fail_closed_parse || return nothing
        tree = _parse_suite_source(
            fc.parsed.normalized,
            norm,
            syntax_version;
            fail_closed_parse = true,
        )
        tree === nothing && return nothing
        return (fc.parsed.normalized, tree)
    end
    ap = joinpath(abspath(root), norm)
    isfile(ap) || return nothing
    worktree_path_safe_to_read(root, norm) || return nothing
    src = normalize_source(read_worktree_lint_string(root, norm))
    tree = _parse_suite_source(src, norm, syntax_version; fail_closed_parse = fail_closed_parse)
    tree === nothing && return nothing
    return (src, tree)
end

function _suite_reachable_paths(
        runtests_src::AbstractString,
        runtests_tree::Union{Nothing, SyntaxTree},
        root::AbstractString,
        sha::Union{Nothing, AbstractString},
        contexts::Vector{FileContext},
        syntax_version::VersionNumber;
        fail_closed_parse::Bool = false,
    )
    src = normalize_source(runtests_src)
    tree = runtests_tree
    if tree === nothing
        tree = _parse_suite_source(
            src,
            RUNTESTS_REL,
            syntax_version;
            fail_closed_parse = fail_closed_parse,
        )
        tree === nothing && return (Set{String}(), false)
    end
    seeds = literal_include_graph(src; tree = tree, syntax_version = syntax_version)
    reached = Set(_normalize_test_include_path(p) for p in seeds)
    queue = collect(reached)
    while !isempty(queue)
        rel = popfirst!(queue)
        got = _read_suite_test_file(
            root,
            rel,
            sha,
            contexts,
            syntax_version;
            fail_closed_parse = fail_closed_parse,
        )
        got === nothing && return (reached, false)
        fsrc, ft = got
        for inc in _literal_includes_in_file(ft, fsrc)
            inc in reached && continue
            push!(reached, inc)
            push!(queue, inc)
        end
    end
    return (reached, true)
end

function _suite_reachable_paths_for_assertion_ratchet(
        runtests_src::AbstractString,
        runtests_tree::Union{Nothing, SyntaxTree},
        root::AbstractString,
        sha::Union{Nothing, AbstractString},
        contexts::Vector{FileContext},
        syntax_version::VersionNumber,
    )
    return _suite_reachable_paths(
        runtests_src,
        runtests_tree,
        root,
        sha,
        contexts,
        syntax_version;
        fail_closed_parse = true,
    )
end

function _ti_test_macro_counts_assertion(
        mname::AbstractString,
        node::SyntaxTree,
        pos::Int,
        source::AbstractString,
        consts::Dict{String, TestFoldConst},
        policy::PolicyBundle,
        path::String,
        diags::Vector{Violation},
    )
    mname == "test_throws" && return (1, false)
    mname == "test" || return (0, false)
    args, argpos = _macrocall_args(node, pos)
    if isempty(args)
        return (1, false)
    end
    cond = args[1]
    cp = argpos[1]
    fold_res = test_condition_fold_result(cond, source, cp, consts)
    if fold_res == TEST_FOLD_TRIVIAL
        return (0, false)
    end
    if fold_res == TEST_FOLD_BUDGET
        push_analysis_incomplete!(
            diags,
            policy,
            path,
            source,
            pos,
            pos + syntax_span(node) - 1,
            TEST_INTEGRITY_RULE,
        )
        return (0, true)
    end
    vac = classify_vacuous_test_condition(cond, source, cp)
    vac == TEST_COND_EXACT_TRIVIAL && return (0, false)
    return (1, false)
end

function _walk_count_assertions!(
        total::Ref{Int},
        incomplete::Ref{Bool},
        node::SyntaxTree,
        pos::Int,
        source::AbstractString,
        consts::Dict{String, TestFoldConst},
        policy::PolicyBundle,
        path::String,
        diags::Vector{Violation},
    )
    if syntax_kind(node) == KMacro || syntax_kind(node) == KQuote
        return nothing
    end
    if syntax_kind(node) == KMacrocall
        mname = _ti_macrocall_name(node, source, pos)
        mname in _TI_ASSERTION_MACROS && begin
            n, inc = _ti_test_macro_counts_assertion(mname, node, pos, source, consts, policy, path, diags)
            inc && (incomplete[] = true)
            total[] += n
        end
    end
    for (c, cp) in _child_positions(node, pos)[1]
        syntax_is_trivia(c) || _walk_count_assertions!(
            total,
            incomplete,
            c,
            cp,
            source,
            consts,
            policy,
            path,
            diags,
        )
    end
    return nothing
end

function _count_assertions_in_file(
        tree::SyntaxTree,
        src::AbstractString,
        policy::PolicyBundle,
        path::String,
        diags::Vector{Violation},
    )
    consts = collect_toplevel_const_bindings(tree, src)
    total = Ref(0)
    incomplete = Ref(false)
    _walk_count_assertions!(total, incomplete, tree, 1, src, consts, policy, path, diags)
    return total[], incomplete[]
end

function _suite_assertion_counts(
        reached::Set{String},
        root::AbstractString,
        sha::Union{Nothing, AbstractString},
        contexts::Vector{FileContext},
        policy::PolicyBundle,
        syntax_version::VersionNumber,
        diags::Vector{Violation};
        fail_closed_parse::Bool = false,
    )
    counts = Dict{String, Int}()
    for rel in reached
        got = _read_suite_test_file(
            root,
            rel,
            sha,
            contexts,
            syntax_version;
            fail_closed_parse = fail_closed_parse,
        )
        got === nothing && return (counts, false)
        src, tree = got
        n, inc = _count_assertions_in_file(tree, src, policy, rel, diags)
        inc && return (counts, false)
        counts[rel] = n
    end
    return (counts, true)
end

function _push_assertion_ratchet_incomplete_for_contexts!(
        diags::Vector{Violation},
        policy::PolicyBundle,
        root::AbstractString,
        contexts::Vector{FileContext},
    )
    for fc in contexts
        fc.parse_error === nothing && continue
        path = normalize_path(fc.parsed.path)
        !_under_test_tree(path) && continue
        src = fc.parsed.normalized
        push_analysis_incomplete_unparsed!(
            diags,
            policy,
            path,
            src,
            1,
            min(4, ncodeunits(src)),
            TEST_INTEGRITY_RULE,
        )
        return nothing
    end
    return _push_assertion_ratchet_incomplete!(diags, policy, root, contexts)
end

function _push_assertion_ratchet_incomplete!(
        diags::Vector{Violation},
        policy::PolicyBundle,
        root::AbstractString,
        contexts::Vector{FileContext},
    )
    head_src = _head_runtests_normalized(contexts, root)
    if isempty(head_src) && isfile(joinpath(abspath(root), RUNTESTS_REL))
        ap = joinpath(abspath(root), RUNTESTS_REL)
        raw =
            worktree_path_is_symlink(root, RUNTESTS_REL) ?
            read_worktree_symlink_text(ap) :
            read_worktree_lint_string(root, RUNTESTS_REL)
        head_src = normalize_source(String(raw))
    end
    isempty(head_src) && (head_src = " ")
    push_analysis_incomplete!(
        diags,
        policy,
        RUNTESTS_REL,
        head_src,
        1,
        min(4, ncodeunits(head_src)),
        TEST_INTEGRITY_RULE,
    )
    return nothing
end

function _diff_assertion_ratchet!(
        diags::Vector{Violation},
        policy::PolicyBundle,
        root::AbstractString,
        diff_base::AbstractString,
        diff_scope::Union{Nothing, DiffScope},
        contexts::Vector{FileContext},
        syntax_version::VersionNumber,
    )
    for fc in contexts
        fc.parsed.path == RUNTESTS_REL && file_context_symlink_text_only(fc) && return nothing
    end
    sha = git_resolve_commit_sha(root, diff_base)
    head_src = _head_runtests_normalized(contexts, root)
    head_tree = nothing
    for fc in contexts
        fc.parsed.path == RUNTESTS_REL && (head_tree = fc.tree)
    end
    git_tree_path_exists(root, sha, RUNTESTS_REL) || begin
        _push_assertion_ratchet_incomplete!(diags, policy, root, contexts)
        return nothing
    end
    base_rt = git_show_blob_at_commit(root, sha, RUNTESTS_REL)
    base_reached, base_ok = _suite_reachable_paths_for_assertion_ratchet(
        base_rt,
        nothing,
        root,
        sha,
        contexts,
        syntax_version,
    )
    head_reached = Set{String}()
    head_ok = !isempty(head_src)
    if head_ok
        head_reached, head_ok = _suite_reachable_paths_for_assertion_ratchet(
            head_src,
            head_tree,
            root,
            nothing,
            contexts,
            syntax_version,
        )
    end
    if !base_ok || !head_ok
        _push_assertion_ratchet_incomplete_for_contexts!(diags, policy, root, contexts)
        return nothing
    end
    base_counts, base_counts_ok = _suite_assertion_counts(
        base_reached,
        root,
        sha,
        contexts,
        policy,
        syntax_version,
        diags;
        fail_closed_parse = true,
    )
    head_counts, head_counts_ok = _suite_assertion_counts(
        head_reached,
        root,
        nothing,
        contexts,
        policy,
        syntax_version,
        diags;
        fail_closed_parse = true,
    )
    if !base_counts_ok || !head_counts_ok
        _push_assertion_ratchet_incomplete_for_contexts!(diags, policy, root, contexts)
        return nothing
    end
    base_total = sum(values(base_counts))
    head_total = sum(values(head_counts))
    parts = String[]
    for rel in sort(collect(union(keys(base_counts), keys(head_counts))))
        bc = get(base_counts, rel, 0)
        hc = get(head_counts, rel, 0)
        hc < bc && push!(parts, "$rel: $bc -> $hc")
    end
    head_total >= base_total && return nothing
    report_path = RUNTESTS_REL
    if !isempty(parts)
        report_path = String(split(parts[1], ": ", limit = 2)[1])
    end
    anchor_src = isempty(head_src) ? base_rt : head_src
    if report_path != RUNTESTS_REL
        got = _read_suite_test_file(root, report_path, nothing, contexts, syntax_version)
        got !== nothing && (anchor_src = got[1])
    end
    changed =
        diff_scope === nothing ? Set{Int}() : diff_changed_lines(diff_scope, report_path)
    anchor_line = isempty(changed) ? 1 : minimum(changed)
    b0, _, stop = line_byte_span(anchor_src, anchor_line)
    le = stop > b0 ? stop - 1 : b0
    b1 = min(le, ncodeunits(anchor_src))
    b1 < b0 && (b0 = 1; b1 = min(4, ncodeunits(anchor_src)))
    _push_test_integrity!(
        diags,
        policy,
        TestIntegrityDetection.ASSERTION_COUNT_DECREASED,
        report_path,
        anchor_src,
        b0,
        b1,
        "@test/@test_throws assertion count decreased ($base_total -> $head_total)",
        disposition = FindingDisposition.NEEDS_HUMAN_APPROVAL,
    )
    return nothing
end

function _file_test_integrity_syntax(fc::FileContext, policy::PolicyBundle, exit_scope::Bool)
    path = fc.parsed.path
    !_under_test_tree(path) && return Violation[]
    !julia_source_path(path) && return Violation[]
    source = fc.parsed.normalized
    tree = fc.tree
    tree === nothing && return Violation[]
    consts = collect_toplevel_const_bindings(tree, source)
    diags = Violation[]
    _walk_test_integrity_syntax!(diags, policy, path, source, tree, consts, exit_scope)
    return diags
end

function _diff_test_skip_broken!(
        diags::Vector{Violation},
        policy::PolicyBundle,
        root::AbstractString,
        path::String,
        head_src::AbstractString,
        base_ref::AbstractString;
        head_tree = nothing,
        syntax_version::VersionNumber,
    )
    sha = git_resolve_commit_sha(root, base_ref)
    ht = _head_syntax_tree_fail_closed(head_tree, head_src, path, syntax_version)
    ht === nothing && return nothing
    counts = _count_macro_ops(ht, head_src, _SKIP_BROKEN_MACROS)
    base_counts = if git_tree_path_exists(root, sha, path)
        base_src = git_show_blob_at_commit(root, sha, path)
        base_tree = parse_source(base_src; filename = path, syntax_version = syntax_version)
        _count_macro_ops(base_tree, base_src, _SKIP_BROKEN_MACROS)
    else
        Dict(m => 0 for m in _SKIP_BROKEN_MACROS)
    end
    for m in _SKIP_BROKEN_MACROS
        get(counts, m, 0) <= get(base_counts, m, 0) && continue
        ln, b0, b1 = _first_macro_line(ht, head_src, m)
        ln == 0 && (b0 = 1; b1 = min(4, ncodeunits(head_src)))
        det =
            m == "test_skip" ? TestIntegrityDetection.TEST_SKIP_COUNT :
            TestIntegrityDetection.TEST_BROKEN_COUNT
        _push_test_integrity!(
            diags,
            policy,
            det,
            path,
            head_src,
            b0,
            b1,
            "@$m count increased ($(get(base_counts, m, 0)) -> $(get(counts, m, 0)))",
        )
    end
    return nothing
end

function _diff_runtests_removed!(
        diags::Vector{Violation},
        policy::PolicyBundle,
        root::AbstractString,
        head_src::AbstractString,
        base_ref::AbstractString,
        contexts::Vector{FileContext},
        path_events::Vector{DiffPathEvent};
        head_tree = nothing,
        syntax_version::VersionNumber,
    )
    path = RUNTESTS_REL
    sha = git_resolve_commit_sha(root, base_ref)
    git_tree_path_exists(root, sha, path) || return
    base_src = git_show_blob_at_commit(root, sha, path)
    base_tree = parse_source(base_src; filename = path, syntax_version = syntax_version)
    ht = _head_syntax_tree_fail_closed(head_tree, head_src, path, syntax_version)
    ht === nothing && return nothing
    base_entries = Set((e.kind, e.key, e.unresolved) for e in _runtests_entries(base_tree, base_src))
    head_entries = Set((e.kind, e.key, e.unresolved) for e in _runtests_entries(ht, head_src))
    base_driver_includes = Set(_include_key_normalize(p) for p in _driver_reachable_include_paths(base_tree, base_src))
    head_driver_includes = Set(_include_key_normalize(p) for p in _driver_reachable_include_paths(ht, head_src))
    for ek in base_entries
        ek in head_entries && continue
        kind, key, unresolved = ek
        if kind == :include
            !unresolved && _runtests_include_removal_accounted_for(
                key,
                root,
                sha,
                contexts,
                path_events,
                base_driver_includes,
                head_driver_includes,
                ht,
                head_src,
                syntax_version,
            ) && continue
        elseif kind == :testset
            !unresolved && _testset_title_in_head_includes(key, contexts, ht, head_src) && continue
        end
        label = if kind == :include
            unresolved ? key : "include($key)"
        else
            unresolved ? key : "@testset \"$key\""
        end
        _push_test_integrity_file!(
            diags,
            policy,
            TestIntegrityDetection.RUNTESTS_REMOVED,
            path,
            "removed from test/runtests.jl: $label",
        )
    end
    return nothing
end

function _diff_approx_tolerances!(
        diags::Vector{Violation},
        policy::PolicyBundle,
        path::String,
        head_src::AbstractString,
        base_src::AbstractString,
        changed::Set{Int};
        head_tree = nothing,
        syntax_version::VersionNumber,
    )
    ht = _head_syntax_tree_fail_closed(head_tree, head_src, path, syntax_version)
    ht === nothing && return nothing
    base_tree = parse_source(base_src; filename = path, syntax_version = syntax_version)
    head_snaps = _collect_approx_tolerances(ht, head_src)
    base_snaps = _collect_approx_tolerances(base_tree, base_src)
    base_by_key = Dict{String, ApproxTolSnapshot}()
    for s in base_snaps
        !haskey(base_by_key, s.pairing_key) && (base_by_key[s.pairing_key] = s)
    end
    for snap in head_snaps
        on_changed = snap.line in changed
        !on_changed && continue
        base = get(base_by_key, snap.pairing_key, nothing)
        base === nothing && continue
        loosen = _tol_grew(base.atol, snap.atol) || _tol_grew(base.rtol, snap.rtol)
        loosen || continue
        _push_test_integrity!(
            diags,
            policy,
            TestIntegrityDetection.TOL_LOOSENED,
            path,
            head_src,
            snap.byte_start,
            snap.byte_end,
            "isapprox/≈ tolerance loosened vs base (atol=$(base.atol) rtol=$(base.rtol) -> atol=$(snap.atol) rtol=$(snap.rtol))",
        )
    end
    return nothing
end

function _normalize_test_include_path(path::AbstractString)
    p = normalize_path(path)
    !startswith(p, "test/") && (p = "test/" * lstrip(p, '/'))
    return p
end

function _include_paths_match(a::AbstractString, b::AbstractString)
    return _normalize_test_include_path(a) == _normalize_test_include_path(b)
end

function _head_runtests_normalized(contexts::Vector{FileContext}, root::AbstractString)
    for fc in contexts
        fc.parsed.path == RUNTESTS_REL && return fc.parsed.normalized
    end
    ap = joinpath(abspath(root), RUNTESTS_REL)
    isfile(ap) || return ""
    raw =
        worktree_path_is_symlink(root, RUNTESTS_REL) ?
        read_worktree_symlink_text(ap) :
        read_worktree_lint_string(root, RUNTESTS_REL)
    return normalize_source(String(raw))
end

function _base_runtests_include_set(
        root::AbstractString,
        sha::AbstractString,
        syntax_version::VersionNumber,
    )
    git_tree_path_exists(root, sha, RUNTESTS_REL) || return Set{String}()
    base_src = git_show_blob_at_commit(root, sha, RUNTESTS_REL)
    return Set(
        _normalize_test_include_path(p) for p in
            literal_include_graph(base_src; syntax_version = syntax_version) if p != RUNTESTS_REL
    )
end

function _head_runtests_include_set(
        head_src::AbstractString;
        tree = nothing,
        syntax_version::VersionNumber,
    )
    isempty(head_src) && return Set{String}()
    greentree = tree
    if greentree === nothing
        greentree = _parse_suite_source_fail_closed(head_src, RUNTESTS_REL, syntax_version)
        greentree === nothing && return Set{String}()
    end
    return Set(
        _normalize_test_include_path(p) for p in literal_include_graph(
                head_src;
                tree = greentree,
                syntax_version = syntax_version,
            ) if p != RUNTESTS_REL
    )
end

function _diff_anchor_for_deleted(diff_scope::DiffScope, contexts::Vector{FileContext}, root::AbstractString)
    for f in diff_scope.files
        f.status in ('A', 'M') || continue
        startswith(f.path, "test/") || continue
        for fc in contexts
            fc.parsed.path == f.path && return (f.path, fc.parsed.normalized)
        end
    end
    for fc in contexts
        fc.parsed.path == RUNTESTS_REL && return (RUNTESTS_REL, fc.parsed.normalized)
    end
    ap = joinpath(abspath(root), RUNTESTS_REL)
    if isfile(ap)
        src =
            worktree_path_is_symlink(root, RUNTESTS_REL) ?
            read_worktree_symlink_text(ap) :
            read_worktree_lint_string(root, RUNTESTS_REL)
        return (RUNTESTS_REL, normalize_source(String(src)))
    end
    for f in diff_scope.files
        f.status in ('A', 'M') && return (f.path, "")
    end
    return (RUNTESTS_REL, "")
end

function _push_deleted_test_file!(
        diags::Vector{Violation},
        policy::PolicyBundle,
        det::TestIntegrityDetection.T,
        anchor_path::String,
        anchor_src::AbstractString,
        diff_scope::DiffScope,
        deleted_rel::String,
        msg::String,
    )
    lvl = _test_integrity_effective_level(policy, det)
    lvl == Level.ALLOW && return nothing
    intent, do_not = _test_integrity_spec(policy)
    report_path = _normalize_test_include_path(deleted_rel)
    if report_path != _normalize_test_include_path(RUNTESTS_REL) && !isempty(anchor_src)
        changed = diff_changed_lines(diff_scope, anchor_path)
        line = isempty(changed) ? 1 : minimum(changed)
        if anchor_path == RUNTESTS_REL
            key = replace(basename(deleted_rel), "\\" => "/")
            keyq = "\"$key\""
            for (i, ln) in enumerate(split(anchor_src, '\n'; keepempty = true))
                occursin("include", ln) && occursin(keyq, ln) && (line = i; break)
            end
        end
        b0, _, stop = line_byte_span(anchor_src, line)
        le = stop > b0 ? stop - 1 : b0
        b1 = min(le, ncodeunits(anchor_src))
        b1 < b0 && (b1 = min(4, ncodeunits(anchor_src)); b0 = 1)
        sp = span_from_byte_range(anchor_src, b0, b1)
        push!(
            diags,
            Violation(
                TEST_INTEGRITY_RULE,
                Origin.AGENTRULELINT,
                lvl,
                report_path,
                sp,
                sp.start_line,
                "",
                ExpectStatus.DELETED_TEST,
                false,
                msg,
                intent,
                do_not,
            ),
        )
        return nothing
    end
    push!(
        diags,
        Violation(
            TEST_INTEGRITY_RULE,
            Origin.AGENTRULELINT,
            lvl,
            report_path,
            Span(),
            0,
            "",
            ExpectStatus.DELETED_TEST,
            false,
            msg,
            intent,
            do_not,
        ),
    )
    return nothing
end

function _rename_covers_include(old_rel::String, head_includes::Set{String}, events::Vector{DiffPathEvent})
    for ev in events
        ev.status != 'R' && continue
        isempty(ev.old_path) && continue
        _include_paths_match(ev.old_path, old_rel) || continue
        new_rel = _normalize_test_include_path(ev.path)
        new_rel in head_includes && return true
        any(inc -> _include_paths_match(inc, new_rel), head_includes) && return true
    end
    return false
end

function _diff_deleted_test_files!(
        policy::PolicyBundle,
        root::AbstractString,
        diff_base::AbstractString,
        diff_scope::DiffScope,
        contexts::Vector{FileContext},
        path_events::Vector{DiffPathEvent},
        syntax_version::VersionNumber,
    )
    diags = Violation[]
    sha = git_resolve_commit_sha(root, diff_base)
    anchor_path, anchor_src = _diff_anchor_for_deleted(diff_scope, contexts, root)
    head_rt = _head_runtests_normalized(contexts, root)
    runtests_tree = nothing
    for fc in contexts
        if fc.parsed.path == RUNTESTS_REL
            runtests_tree = fc.tree
            break
        end
    end
    head_includes = _head_runtests_include_set(
        head_rt;
        tree = runtests_tree,
        syntax_version = syntax_version,
    )
    base_includes = _base_runtests_include_set(root, sha, syntax_version)

    for f in diff_scope.files
        if f.path == RUNTESTS_REL && f.status == 'D'
            _push_deleted_test_file!(
                diags,
                policy,
                TestIntegrityDetection.DELETED_RUNTESTS,
                anchor_path,
                anchor_src,
                diff_scope,
                RUNTESTS_REL,
                "deleted test/runtests.jl in diff",
            )
        end
    end
    for ev in path_events
        ev.status == 'R' || continue
        normalize_path(ev.old_path) != RUNTESTS_REL && continue
        _push_deleted_test_file!(
            diags,
            policy,
            TestIntegrityDetection.DELETED_RUNTESTS,
            anchor_path,
            anchor_src,
            diff_scope,
            RUNTESTS_REL,
            "deleted test/runtests.jl in diff",
        )
    end

    deleted_paths = Set{String}()
    for ev in path_events
        if ev.status == 'D'
            startswith(ev.path, "test/") &&
                push!(deleted_paths, _normalize_test_include_path(ev.path))
        elseif ev.status == 'R' && !isempty(ev.old_path)
            startswith(ev.old_path, "test/") &&
                push!(deleted_paths, _normalize_test_include_path(ev.old_path))
        end
    end

    for rel in deleted_paths
        rel == _normalize_test_include_path(RUNTESTS_REL) && continue
        _rename_covers_include(rel, head_includes, path_events) && continue
        covered = false
        for base_inc in base_includes
            _include_paths_match(base_inc, rel) || continue
            covered = true
            break
        end
        covered || continue
        include_removed = runtests_tree !== nothing &&
            _include_removed_from_head_driver(rel, runtests_tree, head_rt)
        if include_removed
            _push_deleted_test_file!(
                diags,
                policy,
                TestIntegrityDetection.DELETED_TEST_REFERENCED,
                anchor_path,
                anchor_src,
                diff_scope,
                rel,
                "deleted test file still referenced from base test/runtests.jl (include removed in same diff): $rel",
            )
        else
            _push_deleted_test_file!(
                diags,
                policy,
                TestIntegrityDetection.DELETED_TEST_REFERENCED,
                anchor_path,
                anchor_src,
                diff_scope,
                rel,
                "deleted test file still referenced from base test/runtests.jl: $rel",
            )
        end
    end
    return diags
end

function run_test_integrity(
        root::AbstractString,
        contexts::Vector{FileContext},
        policy::PolicyBundle;
        diff_base = nothing,
        diff_scope = nothing,
        syntax_version::VersionNumber,
    )
    _test_integrity_rule_enabled(policy) || return Violation[]
    root = abspath(String(root))
    exit_paths = Set{String}()
    runtests_fc = nothing
    for fc in contexts
        fc.parsed.path == RUNTESTS_REL && (runtests_fc = fc)
    end
    if runtests_fc !== nothing
        if file_context_symlink_text_only(runtests_fc)
            push!(exit_paths, RUNTESTS_REL)
        else
            for p in literal_include_graph(
                    runtests_fc.parsed.normalized;
                    tree = runtests_fc.tree,
                    syntax_version = syntax_version,
                )
                push!(exit_paths, normalize_path(p))
            end
        end
    else
        push!(exit_paths, RUNTESTS_REL)
    end

    diags = Violation[]
    for fc in contexts
        file_context_symlink_text_only(fc) && continue
        exit_scope = normalize_path(fc.parsed.path) in exit_paths
        append!(diags, _file_test_integrity_syntax(fc, policy, exit_scope))
    end

    diff_base === nothing && return diags

    sha = git_resolve_commit_sha(root, diff_base)
    path_events = diff_scope === nothing ? DiffPathEvent[] : git_diff_path_events(root, diff_base)
    if diff_scope !== nothing
        append!(
            diags,
            _diff_deleted_test_files!(
                policy,
                root,
                diff_base,
                diff_scope,
                contexts,
                path_events,
                syntax_version,
            ),
        )
        _diff_assertion_ratchet!(
            diags,
            policy,
            root,
            diff_base,
            diff_scope,
            contexts,
            syntax_version,
        )
    end
    for fc in contexts
        file_context_symlink_text_only(fc) && continue
        path = fc.parsed.path
        !_under_test_tree(path) && continue
        !julia_source_path(path) && continue
        if diff_scope !== nothing
            st = diff_path_status(diff_scope, path)
            st == 'D' && continue
            changed = diff_changed_lines(diff_scope, path)
            runtests_in_diff = path == RUNTESTS_REL && st in ('A', 'M', 'R', 'C')
            isempty(changed) && !runtests_in_diff && continue
        else
            changed = Set{Int}()
        end
        head_src = fc.parsed.normalized
        _diff_test_skip_broken!(
            diags,
            policy,
            root,
            path,
            head_src,
            diff_base;
            head_tree = fc.tree,
            syntax_version = syntax_version,
        )
        if path == RUNTESTS_REL && diff_scope !== nothing
            _diff_runtests_removed!(
                diags,
                policy,
                root,
                head_src,
                diff_base,
                contexts,
                path_events;
                head_tree = fc.tree,
                syntax_version = syntax_version,
            )
        end
        git_tree_path_exists(root, sha, path) || continue
        base_src = git_show_blob_at_commit(root, sha, path)
        _diff_approx_tolerances!(
            diags,
            policy,
            path,
            head_src,
            base_src,
            changed;
            head_tree = fc.tree,
            syntax_version = syntax_version,
        )
    end
    return diags
end

const TEST_INTEGRITY_RULE_DEF = RuleDef(
    TEST_INTEGRITY_RULE,
    Origin.AGENTRULELINT,
    Level.DENY,
    "Keep tests from being hollowed out or silently disabled.",
    "Replace assertions with trivially true forms, broaden throws, skip without reason, or drop covered tests.",
    "Restore an assertion that exercises the code under test; fix the implementation, not the test.",
    "vacuous or weakened test assertion",
    RuleClassification.PER_ROW,
    Dict{Symbol, String}(),
    "test_integrity.jl",
    "test_test_integrity.jl",
    ("test/corpus/test_integrity_trivial_true.jl",),
)
