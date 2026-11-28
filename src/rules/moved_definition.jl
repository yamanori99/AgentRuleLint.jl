# Opt-in preset `moved-definition`: cross-file definition relocation under --diff.

const _MOVED_DEFINITION_EXPLAIN_ANCHOR = """
Under `--diff`, compares top-level `function`, `const`, and `macro` definitions removed
on the base side with definitions added on the head side. A hit means the identifier-normalized
syntax tree of the whole definition matches, the paths differ, and the name may differ.
"""

const _MOVED_DEFINITION_EXPLAIN_CONFIG = """
Opt-in via `presets = ["moved-definition"]` in `$CONFIG_FILENAME`.
`[rules.moved-definition]` without the preset is ConfigError.
"""

const _MOVED_DEFINITION_EXPLAIN_DETAIL = """
Identifiers normalized: in a deterministic preorder walk of the definition statement,
every JuliaSyntax `Identifier` and `macro_name` leaf becomes the fixed token `§ID§`;
other leaves keep trimmed source text; internal nodes record their JuliaSyntax kind;
trivia is omitted. Two definitions match only when those fingerprints are identical
(heuristic near-matches do not count).

In-file rename with the same path is not reported (legitimate refactor).
Cross-file reappearance after deletion is reported; when the deleted definition was
under a protected path (per `protected-paths` policy), the message says so.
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
    "Flag top-level definitions removed in a diff that reappear elsewhere with the same normalized body.",
    "Move helper implementations to another file or rename them to hide deletions from review.",
    Dict{Symbol, String}(),
    "moved_definition.jl",
    "test_moved_definition.jl",
    (
        "test/corpus/moved_definition_observed_json_helper.jl",
        "test/corpus/moved_definition_similar_body.jl",
    ),
)

function _moved_definition_docs(policy::PolicyBundle)
    cfg = policy.moved_definition
    spec = get(policy.rules, MOVED_DEFINITION_RULE, nothing)
    intent = isempty(cfg.intent) ? MOVED_DEFINITION_RULE_DEF.intent : cfg.intent
    do_not = isempty(cfg.do_not) ? MOVED_DEFINITION_RULE_DEF.do_not : cfg.do_not
    level = spec === nothing ? MOVED_DEFINITION_RULE_DEF.default_level : spec.level
    eff = _effective_rule_level(policy, level)
    return intent, do_not, eff
end

function _defs_from_source(text::AbstractString, path::AbstractString)
    tree = parse_source(text; filename = path)
    src = normalize_source(text)
    defs = collect_toplevel_definitions(tree, src)
    return defs, src
end

function _diff_definition_pools(base_defs::Vector{ToplevelDefinition}, head_defs::Vector{ToplevelDefinition}, base_src::AbstractString, head_src::AbstractString)
    base_by_name = Dict(d.name => d for d in base_defs)
    head_by_name = Dict(d.name => d for d in head_defs)
    removed = ToplevelDefinition[]
    added = ToplevelDefinition[]
    for d in base_defs
        h = get(head_by_name, d.name, nothing)
        fp_d = definition_fingerprint(d, base_src)
        fp_h = h === nothing ? "" : definition_fingerprint(h, head_src)
        if h === nothing || fp_d != fp_h
            push!(removed, d)
        end
    end
    for d in head_defs
        b = get(base_by_name, d.name, nothing)
        fp_d = definition_fingerprint(d, head_src)
        fp_b = b === nothing ? "" : definition_fingerprint(b, base_src)
        if b === nothing || fp_d != fp_b
            push!(added, d)
        end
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

function _moved_definition_message(deleted_path::String, deleted_name::String, added::ToplevelDefinition, protected_deleted::Bool)
    core =
        "definition `$deleted_name` removed from $deleted_path reappears as `$(added.name)` with the same normalized syntax tree"
    protected_deleted && (core *= " (deleted side was a protected path)")
    return core
end

function enforce_moved_definitions(
        root::AbstractString,
        base::AbstractString,
        policy::PolicyBundle,
    )
    cfg = policy.moved_definition
    !cfg.active && return Violation[]
    spec = get(policy.rules, MOVED_DEFINITION_RULE, nothing)
    spec === nothing && return Violation[]
    intent, do_not, eff = _moved_definition_docs(policy)
    eff == Level.ALLOW && return Violation[]

    sha = git_resolve_commit_sha(root, base)
    path_events = git_diff_path_events(root, base)
    paths = _moved_definition_jl_paths(path_events)

    removed_all = Tuple{String, ToplevelDefinition, String}[]
    added_all = Tuple{String, ToplevelDefinition, String}[]

    root = abspath(String(root))
    for path in paths
        base_text = git_tree_path_exists(root, sha, path) ? git_show_blob_at_commit(root, sha, path) : ""
        head_path = joinpath(root, path)
        head_text = isfile(head_path) ? read(head_path, String) : ""
        base_defs, base_src = _defs_from_source(base_text, path)
        head_defs, head_src = _defs_from_source(head_text, path)
        removed, added = _diff_definition_pools(base_defs, head_defs, base_src, head_src)
        for d in removed
            push!(removed_all, (path, d, base_src))
        end
        for d in added
            push!(added_all, (path, d, head_src))
        end
    end

    removed_by_fp = Dict{String, Vector{Tuple{String, ToplevelDefinition}}}()
    for (path, d, src) in removed_all
        fp = definition_fingerprint(d, src)
        push!(get!(removed_by_fp, fp, Tuple{String, ToplevelDefinition}[]), (path, d))
    end

    diags = Violation[]
    reported = Set{Tuple{String, Int}}()
    for (add_path, added, head_src) in added_all
        fp = definition_fingerprint(added, head_src)
        cands = get(removed_by_fp, fp, nothing)
        cands === nothing && continue
        for (del_path, deleted) in cands
            del_path == add_path && continue
            key = (add_path, added.byte_start)
            key in reported && continue
            push!(reported, key)
            protected, _ = classify_protected_path(del_path, policy)
            msg = _moved_definition_message(del_path, deleted.name, added, protected)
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