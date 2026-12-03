# Opt-in preset `moved-definition`: definition relocation under --diff.

const _MOVED_DEFINITION_EXPLAIN_ANCHOR = """
Under `--diff`, compares `function`, `const`, and `macro` definitions removed on the base
side with definitions added on the head side. A hit means the alpha-renamed syntax tree
of the whole definition matches and the definition name or path differs.
"""

const _MOVED_DEFINITION_EXPLAIN_CONFIG = """
Opt-in via `presets = ["moved-definition"]` in `$CONFIG_FILENAME`.
`[rules.moved-definition]` without the preset is ConfigError.
"""

const _MOVED_DEFINITION_EXPLAIN_DETAIL = """
Alpha-renaming applies only at binding sites and value references: parameters, locals,
`for`/`catch`/`do`/`->` bindings, `where` type parameters, tuple destructure, and
comprehension loop variables in `in` map to `§αN§`; comprehension bodies and
tuple values on the RHS of `=` keep free names literal. Field names after `.`,
keyword names in signatures and calls (semicolon and comma forms), NamedTuple
field names, qualified callee names, and `global` names stay literal. `const`
names stay literal (a renamed `const` is not matched).
Callees, types, and other free names keep trimmed source text. One scope per
definition (inner shadowing is not modeled). Trivia is omitted from fingerprints.

Scanned sites: file top level, `module` bodies, and `@testset` blocks. `struct` /
`mutable struct` definitions are not compared.

Comprehensions with an `if` filter are not matched (generator binding for the
filtered form is incomplete).

When a snippet exists, `human` output shows a capped source excerpt on the
finding line. The full relocation message (`definition … reappears as …`) appears
in `human` and `json` output.

Cross-file and in-file reappearances after deletion are reported. When the deleted
definition was under a protected path (per `protected-paths` policy), the message says so.

For rename pairs from diff name-status (`R`, `old_path` → `path`), a definition removed on the old path
that reappears on the new path with the same name and fingerprint is treated as unchanged
(not reported). Renames inside the pair (same fingerprint, different binding name) are still
reported. Git copy events (`C`) do not get this suppression. When a rename record has no
`old_path`, rename-pair suppression is skipped (fail-closed).
"""

function moved_definition_explain_extra()
    return Dict{Symbol, String}(
        :anchor_line => strip(_MOVED_DEFINITION_EXPLAIN_ANCHOR),
        :config => strip(_MOVED_DEFINITION_EXPLAIN_CONFIG),
        :detail => strip(_MOVED_DEFINITION_EXPLAIN_DETAIL),
    )
end

const MOVED_DEFINITION_RULE_DEF = RuleDef(
    MOVED_DEFINITION_RULE,
    Origin.PRESET,
    Level.WARN,
    "Flag definitions removed in a diff that reappear elsewhere with the same normalized body.",
    "Move helper implementations to another file or rename them to hide deletions from review.",
    "Confirm the move in review or restore the definition at its original location.",
    "definition moved elsewhere in the diff",
    RuleClassification.HEURISTIC,
    Dict{Symbol, String}(),
    "moved_definition.jl",
    "test_moved_definition.jl",
    (
        "test/corpus/moved_definition_observed_json_helper.jl",
        "test/corpus/moved_definition_similar_body.jl",
        "test/corpus/moved_definition_fp_field_access.jl",
        "test/corpus/moved_definition_fp_call_kwarg.jl",
        "test/corpus/moved_definition_fp_call_kwarg_comma.jl",
        "test/corpus/moved_definition_fp_comprehension_body.jl",
        "test/corpus/moved_definition_fp_tuple_rhs.jl",
        "test/corpus/moved_definition_fp_named_tuple.jl",
        "test/corpus/moved_definition_fp_qualified_callee.jl",
        "test/corpus/moved_definition_fp_signature_kwarg.jl",
        "test/corpus/moved_definition_fp_global_name.jl",
    ),
)

function _moved_definition_docs(policy::PolicyBundle)
    cfg = policy.moved_definition
    spec = get(policy.rules, MOVED_DEFINITION_RULE, nothing)
    intent = isempty(cfg.intent) ? MOVED_DEFINITION_RULE_DEF.intent : cfg.intent
    do_not = isempty(cfg.do_not) ? MOVED_DEFINITION_RULE_DEF.do_not : cfg.do_not
    level = spec === nothing ? cfg.level : spec.level
    eff = _effective_rule_level(policy, level)
    return intent, do_not, eff
end

function _defs_from_source(text::AbstractString, path::AbstractString, syntax_version::VersionNumber)
    tree = parse_source(text; filename = path, syntax_version = syntax_version)
    src = normalize_source(text)
    defs = collect_toplevel_definitions(tree, src)
    return defs, src
end

function _definition_unchanged(head_defs::Vector{ToplevelDefinition}, d::ToplevelDefinition)
    fp = definition_fingerprint(d)
    for h in head_defs
        h.name == d.name && definition_fingerprint(h) == fp && return true
    end
    return false
end

function _definition_newly_added(base_defs::Vector{ToplevelDefinition}, d::ToplevelDefinition)
    fp = definition_fingerprint(d)
    for b in base_defs
        b.name == d.name && definition_fingerprint(b) == fp && return false
    end
    return true
end

function _diff_definition_pools(base_defs::Vector{ToplevelDefinition}, head_defs::Vector{ToplevelDefinition})
    removed = ToplevelDefinition[]
    added = ToplevelDefinition[]
    for d in base_defs
        _definition_unchanged(head_defs, d) || push!(removed, d)
    end
    for d in head_defs
        _definition_newly_added(base_defs, d) && push!(added, d)
    end
    return removed, added
end

function _moved_definition_jl_paths(path_events::Vector{DiffPathEvent})
    out = Set{String}()
    for ev in path_events
        for p in (ev.path, ev.old_path)
            p == "" && continue
            julia_source_path(p) && push!(out, normalize_path(p))
        end
    end
    return sort!(collect(out))
end

"""Git rename pairs from diff path events (`R` with non-empty `old_path`); copies are excluded."""
function _moved_definition_git_rename_pairs(path_events::Vector{DiffPathEvent})
    pairs = Tuple{String, String}[]
    for ev in path_events
        ev.status == 'R' || continue
        isempty(ev.old_path) && continue
        julia_source_path(ev.path) || continue
        julia_source_path(ev.old_path) || continue
        push!(pairs, (normalize_path(ev.old_path), normalize_path(ev.path)))
    end
    return pairs
end

function _moved_definition_rename_pair(
        deleted_path::String,
        added_path::String,
        pairs::Vector{Tuple{String, String}},
    )
    for (old_p, new_p) in pairs
        deleted_path == old_p && added_path == new_p && return (old_p, new_p)
    end
    return nothing
end

function _moved_definition_exact_rename_suppress_budgets(
        removed_all::Vector{Tuple{String, ToplevelDefinition}},
        added_all::Vector{Tuple{String, ToplevelDefinition, String}},
        pairs::Vector{Tuple{String, String}},
    )
    budgets = Dict{Tuple{String, String, String, String}, Int}()
    for (old_p, new_p) in pairs
        buckets = Dict{Tuple{String, String}, Vector{Tuple{String, ToplevelDefinition}}}()
        for (path, d) in removed_all
            path == old_p || continue
            key = (d.name, definition_fingerprint(d))
            push!(get!(buckets, key, Tuple{String, ToplevelDefinition}[]), (path, d))
        end
        for (path, d, _) in added_all
            path == new_p || continue
            key = (d.name, definition_fingerprint(d))
            list = get(buckets, key, nothing)
            (list === nothing || isempty(list)) && continue
            pop!(list)
            bk = (old_p, new_p, key[1], key[2])
            budgets[bk] = get(budgets, bk, 0) + 1
        end
    end
    return budgets
end

function _moved_definition_try_exact_rename_suppress!(
        budgets::Dict{Tuple{String, String, String, String}, Int},
        deleted_path::String,
        deleted_name::String,
        deleted_fp::String,
        added_path::String,
        added_name::String,
        added_fp::String,
    )
    deleted_name != added_name && return false
    deleted_fp != added_fp && return false
    bk = (deleted_path, added_path, deleted_name, deleted_fp)
    budget = get(budgets, bk, 0)
    budget < 1 && return false
    budgets[bk] = budget - 1
    return true
end

function _moved_definition_message(
        deleted_path::String,
        deleted_name::String,
        added_path::String,
        added_name::String,
        protected_deleted::Bool,
        rename_pairs::Vector{Tuple{String, String}},
    )
    core =
        "definition `$deleted_name` removed from $deleted_path reappears as `$added_name` with the same normalized syntax tree"
    if deleted_path == added_path && deleted_name != added_name
        core *= " (same file, renamed)"
    elseif deleted_path != added_path &&
            deleted_name != added_name &&
            _moved_definition_rename_pair(deleted_path, added_path, rename_pairs) !== nothing
        core *= " (renamed across $deleted_path → $added_path)"
    end
    protected_deleted && (core *= " (deleted side was a protected path)")
    return core
end

function enforce_moved_definitions(
        root::AbstractString,
        base::AbstractString,
        policy::PolicyBundle,
        syntax_version::VersionNumber,
    )
    cfg = policy.moved_definition
    !cfg.active && return Violation[]
    intent, do_not, eff = _moved_definition_docs(policy)
    eff == Level.ALLOW && return Violation[]

    sha = git_resolve_commit_sha(root, base)
    path_events = git_diff_path_events(root, base)
    rename_pairs = _moved_definition_git_rename_pairs(path_events)
    paths = _moved_definition_jl_paths(path_events)

    removed_all = Tuple{String, ToplevelDefinition}[]
    added_all = Tuple{String, ToplevelDefinition, String}[]

    root = abspath(String(root))
    for path in paths
        base_text = git_tree_path_exists(root, sha, path) ? git_show_blob_at_commit(root, sha, path) : ""
        head_path = joinpath(root, path)
        head_text =
            worktree_path_safe_to_read(root, path) && isfile(head_path) ?
            read_worktree_lint_string(root, path) : ""
        base_defs, _ = _defs_from_source(base_text, path, syntax_version)
        head_defs, head_src = _defs_from_source(head_text, path, syntax_version)
        removed, added = _diff_definition_pools(base_defs, head_defs)
        for d in removed
            push!(removed_all, (path, d))
        end
        for d in added
            push!(added_all, (path, d, head_src))
        end
    end

    suppress_budgets =
        _moved_definition_exact_rename_suppress_budgets(removed_all, added_all, rename_pairs)

    removed_by_fp = Dict{String, Vector{Tuple{String, ToplevelDefinition}}}()
    for (path, d) in removed_all
        fp = definition_fingerprint(d)
        push!(get!(removed_by_fp, fp, Tuple{String, ToplevelDefinition}[]), (path, d))
    end

    diags = Violation[]
    reported = Set{Tuple{String, Int}}()
    for (add_path, added, head_src) in added_all
        fp = definition_fingerprint(added)
        cands = get(removed_by_fp, fp, nothing)
        cands === nothing && continue
        for (del_path, deleted) in cands
            _moved_definition_try_exact_rename_suppress!(
                suppress_budgets,
                del_path,
                deleted.name,
                fp,
                add_path,
                added.name,
                fp,
            ) && continue
            key = (add_path, added.byte_start)
            key in reported && continue
            push!(reported, key)
            protected, _ = classify_protected_path(del_path, policy)
            msg = _moved_definition_message(
                del_path,
                deleted.name,
                add_path,
                added.name,
                protected,
                rename_pairs,
            )
            _push_builtin_violation!(
                diags,
                MOVED_DEFINITION_RULE,
                Origin.PRESET,
                eff,
                add_path,
                head_src,
                added.byte_start,
                added.byte_end,
                msg,
                intent,
                do_not,
            )
        end
    end
    return diags
end
