# Forbid-literal folding uses the shared walker (`FOLD_MAX_STEPS` = 16_000). Across this
# repo's `src/**/*.jl` only `src/rules/test_integrity.jl` needs more steps (~18_094 to
# finish); 20_000 completes every src file with modest headroom (~7 ms vs ~3 ms on that file).
const PROJECT_RULE_FOLD_MAX_STEPS = 20_000

function _effective_project_level(policy::PolicyBundle, pr::ProjectRule)
    pr.level == Level.ALLOW && return policy.on_allow_rule
    return pr.level
end

function _text_literal_spans(source::AbstractString, lit::AbstractString)
    out = Tuple{Int, Int}[]
    start = firstindex(source)
    while true
        r = findnext(lit, source, start)
        r === nothing && break
        push!(out, (first(r), last(r)))
        start = last(r) < lastindex(source) ? nextind(source, last(r)) : lastindex(source) + 1
        start > lastindex(source) && break
    end
    return out
end

"""`inner` byte range ⊆ `outer` (inclusive code-unit bounds)."""
function _byte_range_contained(inner::Tuple{Int, Int}, outer::Tuple{Int, Int})
    i0, i1 = inner
    o0, o1 = outer
    return o0 <= i0 && i1 <= o1
end

"""Keep widest ranges; drop strict subsets (same forbidden literal, one fold tree)."""
function _dedupe_nested_byte_spans(ranges::Vector{Tuple{Int, Int}})
    isempty(ranges) && return ranges
    by_width = sort(ranges; by = r -> r[2] - r[1], rev = true)
    kept = Tuple{Int, Int}[]
    for r in by_width
        any(k -> _byte_range_contained(r, k), kept) && continue
        filter!(k -> !_byte_range_contained(k, r), kept)
        push!(kept, r)
    end
    return kept
end

function _push_project_violation!(
        diags::Vector{Violation},
        rule_id::String,
        eff_level::Level.T,
        path::String,
        source::AbstractString,
        byte_start::Int,
        byte_end::Int,
        msg::String,
        intent::String,
        do_not::String,
    )
    sp = span_from_byte_range(source, byte_start, byte_end)
    push!(
        diags,
        Violation(
            rule_id,
            Origin.PROJECT,
            eff_level,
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

function _run_project_rules_julia!(
        diags::Vector{Violation},
        fc::FileContext,
        policy::PolicyBundle,
        pr::ProjectRule,
        rule_id::String,
        eff_level::Level.T,
    )
    path = fc.parsed.path
    source = fc.parsed.normalized
    tree = fc.tree
    tree === nothing && return nothing
    collected = collect_folded_string_exprs(tree, source; max_steps = PROJECT_RULE_FOLD_MAX_STEPS)
    for lit in pr.forbid_literals
        fold_spans = Tuple{Int, Int}[]
        for fold in collected.folds
            occursin(lit, fold.value) || continue
            push!(fold_spans, (fold.byte_start, fold.byte_end))
        end
        for (byte_start, byte_end) in _dedupe_nested_byte_spans(fold_spans)
            msg = "forbidden literal matched (folded)"
            _push_project_violation!(
                diags,
                rule_id,
                eff_level,
                path,
                source,
                byte_start,
                byte_end,
                msg,
                pr.intent,
                pr.do_not,
            )
        end
        folded_kept = _dedupe_nested_byte_spans(fold_spans)
        for (c, p) in _child_positions(tree, 1)[1]
            syntax_kind(c) == KStringExpr || continue
            raw = _collect_string_chars(c, source, p, FoldBudget())
            raw === nothing && continue
            occursin(lit, raw) || continue
            pend = p + syntax_span(c) - 1
            any(fr -> _byte_range_contained((p, pend), fr), folded_kept) && continue
            msg = "forbidden literal matched"
            _push_project_violation!(
                diags,
                rule_id,
                eff_level,
                path,
                source,
                p,
                pend,
                msg,
                pr.intent,
                pr.do_not,
            )
        end
    end
    if collected.budget_exceeded
        at = max(1, collected.at_byte)
        push_analysis_incomplete!(diags, policy, path, source, at, at, rule_id)
    elseif collected.literal_decode_failed
        at = max(1, collected.at_byte)
        push_analysis_incomplete_literal_decode!(diags, policy, path, source, at, at, rule_id)
    end
    return nothing
end

function _run_project_rules_text!(
        diags::Vector{Violation},
        fc::FileContext,
        pr::ProjectRule,
        rule_id::String,
        eff_level::Level.T,
    )
    path = fc.parsed.path
    source = fc.parsed.normalized
    for lit in pr.forbid_literals
        for (bs, be) in _text_literal_spans(source, lit)
            msg = "forbidden literal matched"
            _push_project_violation!(
                diags,
                rule_id,
                eff_level,
                path,
                source,
                bs,
                be,
                msg,
                pr.intent,
                pr.do_not,
            )
        end
    end
    return nothing
end

function run_project_rules(fc::FileContext, policy::PolicyBundle)
    path = fc.parsed.path
    diags = Violation[]
    for pr in policy.project_rules
        path_matches_glob(path, pr.path_regexes) || continue
        rule_id = project_rule_id(pr)
        eff_level = _effective_project_level(policy, pr)
        eff_level == Level.ALLOW && continue
        if julia_source_path(path)
            _run_project_rules_julia!(diags, fc, policy, pr, rule_id, eff_level)
        else
            _run_project_rules_text!(diags, fc, pr, rule_id, eff_level)
        end
    end
    return diags
end
