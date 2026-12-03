function _unique_violations(diags::Vector{Violation})
    seen = Set{Tuple{String, Span, String, String, Bool}}()
    out = Violation[]
    for d in diags
        key = (d.path, d.span, d.rule_id, d.message, d.suppressed)
        key in seen && continue
        push!(seen, key)
        push!(out, d)
    end
    return out
end

function discover_files(
        root::AbstractString;
        paths = String[],
        diff_base = nothing,
        project_regexes = Regex[],
    )
    return discover_lint_file_set(
        root;
        paths = paths,
        diff_base = diff_base,
        project_regexes = project_regexes,
    ).paths
end

function discover_lint_file_set(
        root::AbstractString;
        paths = String[],
        diff_base = nothing,
        project_regexes = Regex[],
    )
    root = abspath(String(root))
    if !isempty(paths)
        out = String[]
        for p in paths
            p = normalize_path(p)
            ap = isabspath(p) ? p : joinpath(root, p)
            if islink(ap)
                rel = normalize_path(relpath(ap, root))
                selected_for_lint(rel, project_regexes) && push!(out, rel)
            elseif worktree_abspath_safe_to_read(root, ap) && isfile(ap)
                rel = normalize_path(relpath(ap, root))
                selected_for_lint(rel, project_regexes) && push!(out, rel)
            elseif isdir(ap)
                for (dir, _, files) in walkdir(ap; follow_symlinks = false)
                    for f in files
                        rel = normalize_path(relpath(joinpath(dir, f), root))
                        selected_for_lint(rel, project_regexes) && push!(out, rel)
                    end
                end
            end
        end
        rels = sort(unique(out))
        tracked_set, counts_known = _tracked_set_for_classify(root)
        if !counts_known
            return LintFileSet(rels, nothing, nothing, 0)
        end
        n_tracked = count(p -> p in tracked_set, rels)
        n_untracked = length(rels) - n_tracked
        return LintFileSet(rels, n_tracked, n_untracked, 0)
    end
    diff_base !== nothing && return git_diff_lint_file_set(root, diff_base, project_regexes)
    return git_plain_lint_file_set(root, project_regexes)
end

# All scanned targets must be valid UTF-8 (`isvalid(String, bytes)`); invalid bytes
# fail closed before any rule runs (not via incidental JuliaSyntax errors on non-.jl).
function read_parsed_file(root::AbstractString, relpath::AbstractString; follow_symlinks::Bool = false)
    ap = joinpath(root, relpath)
    if islink(ap) && !follow_symlinks
        raw = read_worktree_symlink_text(ap)
        isvalid(String, raw) || throw(SourceError("file is not valid UTF-8: $relpath"))
        norm = normalize_source(raw)
        return ParsedFile(String(relpath), raw, norm)
    end
    if follow_symlinks
        !isfile(ap) && throw(SourceError("file not found: $relpath"))
        bytes = read(ap)
        isvalid(String, bytes) || throw(SourceError("file is not valid UTF-8: $relpath"))
        raw = String(bytes)
    else
        raw = read_worktree_lint_string(root, relpath)
    end
    norm = normalize_source(raw)
    return ParsedFile(String(relpath), raw, norm)
end

function build_file_context(
        root::AbstractString,
        relpath::AbstractString,
        syntax_version::VersionNumber;
        follow_symlinks::Bool = true,
    )
    parsed = read_parsed_file(root, relpath; follow_symlinks = follow_symlinks)
    symlink_text_only = !follow_symlinks && worktree_path_is_symlink(root, relpath)
    tree = nothing
    parse_error = nothing
    if julia_source_path(relpath) && !symlink_text_only
        try
            tree = parse_source(parsed.normalized; filename = parsed.path, syntax_version = syntax_version)
        catch err
            err isa SourceError || rethrow()
            parse_error = err
        end
    end
    expects = if symlink_text_only
        ExpectLine[]
    elseif julia_source_path(relpath)
        tree === nothing ?
            extract_expect_lines_text(parsed.normalized) :
            extract_expect_lines(parsed.normalized, tree)
    else
        extract_expect_lines_text(parsed.normalized)
    end
    return FileContext(parsed, tree, expects, Violation[], syntax_version, parse_error, symlink_text_only)
end

function is_violation_hit(d::Violation)
    d.suppressed && return false
    d.expect_status == ExpectStatus.FULFILLED && return false
    d.level == Level.ALLOW && return false
    return true
end

function _run_check_pipeline(root::AbstractString; kwargs...)
    ensure_git_runtime!(root)
    rt = git_runtime()
    cli_syntax = get(kwargs, :syntax_version_cli, nothing)
    parse_syntax, syntax_source = resolve_target_syntax_version(root; cli_syntax_version = cli_syntax)
    policy, config_notice = resolve_check_policy(
        root;
        config_path = get(kwargs, :config_path, nothing),
        config_from = get(kwargs, :config_from, nothing),
        diff_base = get(kwargs, :diff_base, nothing),
        worktree_config = get(kwargs, :worktree_config, false),
    )
    paths_kw = get(kwargs, :paths, String[])
    user_paths_given = get(kwargs, :user_paths_given, String[])
    diff_base = get(kwargs, :diff_base, nothing)
    allow_paths =
        validate_allow_paths_kw(get(kwargs, :allow_paths, nothing), diff_base)
    diff_scope = diff_base === nothing ? nothing : build_diff_scope(root, diff_base)
    project_regexes = project_rule_path_regexes(policy)
    lint_set = discover_lint_file_set(root; paths = paths_kw, diff_base = diff_base, project_regexes = project_regexes)
    lint_paths_all = lint_set.paths
    rel_files = copy(lint_paths_all)
    apply_files_exclude = get(kwargs, :apply_files_exclude, true)
    if isempty(paths_kw) && apply_files_exclude
        rel_files = filter_files_excluded_paths(rel_files, policy.files_exclude_regexes)
    end
    filter_redundant_worktree_symlinks!(rel_files, root)
    lint_target_set = Set(rel_files)
    validate_user_lint_paths!(root, user_paths_given, rel_files)

    follow_symlinks = false
    contexts = FileContext[
        build_file_context(root, rel, parse_syntax; follow_symlinks = follow_symlinks) for rel in rel_files
    ]
    all_diags = Violation[]

    for fc in contexts
        file_context_symlink_text_only(fc) && continue
        if julia_source_path(fc.parsed.path)
            append!(all_diags, expect_audit_diagnostics(fc, policy))
        else
            append!(all_diags, expect_audit_text_diagnostics(fc, policy))
        end
        append!(all_diags, forbid_rule_suppression_attempt(fc.expects, policy, fc))
        julia_source_path(fc.parsed.path) &&
            append!(all_diags, run_silent_catch(fc, policy))
        append!(all_diags, run_project_rules(fc, policy))
        append!(all_diags, run_builtin_rules(fc, policy))
    end

    append!(
        all_diags,
        run_test_integrity(
            root,
            contexts,
            policy;
            diff_base = diff_base,
            diff_scope = diff_scope,
            syntax_version = parse_syntax,
        ),
    )
    append!(all_diags, run_test_integrity_skip_reason(root, contexts, policy))
    all_diags = dedupe_analysis_incomplete!(all_diags)

    used_by_path = Dict{String, Set{Int}}()
    for (fc, rel) in zip(contexts, rel_files)
        file_context_symlink_text_only(fc) && continue
        path_diags = Violation[]
        idxs = Int[]
        for (di, d) in enumerate(all_diags)
            d.path == rel || continue
            push!(idxs, di)
            push!(path_diags, d)
        end
        eligible = if julia_source_path(rel)
            expects_eligible_for_suppression(
                fc.expects,
                fc.parsed.normalized;
                tree = fc.tree,
                syntax_version = fc.parse_syntax_version,
            )
        else
            expects_eligible_for_suppression_text(fc.expects, fc.parsed.normalized)
        end
        used = apply_expect_suppression!(path_diags, eligible, fc.parsed.normalized)
        for (j, di) in enumerate(idxs)
            all_diags[di] = path_diags[j]
        end
        used_by_path[rel] = used
    end

    for fc in contexts
        file_context_symlink_text_only(fc) && continue
        used = get(used_by_path, fc.parsed.path, Set{Int}())
        append!(all_diags, unused_expect_diagnostics(fc.expects, used, fc, policy, all_diags))
    end

    append!(all_diags, run_manifest_sync(root, policy; diff_base = diff_base, paths = paths_kw))

    pre_filter_violation_counts =
        diff_scope === nothing ? nothing : count_violation_hits(all_diags)

    if diff_scope !== nothing
        path_events = git_diff_path_events(root, diff_scope.base_ref)
        all_diags, _ = filter_diff_violations!(all_diags, diff_scope, path_events)
    end

    if diff_base !== nothing
        append!(all_diags, enforce_diff_worktree_symlinks(root, diff_base, policy))
        append!(all_diags, enforce_protected_paths(root, diff_base, policy))
        append!(all_diags, enforce_moved_definitions(root, diff_base, policy, parse_syntax))
    else
        append!(
            all_diags,
            enforce_plain_worktree_symlinks(root, policy, lint_paths_all, lint_target_set),
        )
    end
    if allow_paths !== nothing
        base = something(diff_base)
        events = git_diff_path_events(root, base)
        append!(all_diags, enforce_scope_paths(events, allow_paths, policy))
    end

    reject_worktree_symlink_policy_file!(root, CEILINGS_REL)
    ceilings_path = joinpath(abspath(root), CEILINGS_REL)
    working_ceil_present = isfile(ceilings_path)
    scope_paths = if diff_scope === nothing
        nothing
    else
        Set(normalize_path(f.path) for f in diff_scope.files if f.status != 'D')
    end
    if diff_base !== nothing
        base_present, base_ceilings = load_ceilings_at_git_ref(root, diff_base, policy)
        working_ceilings = working_ceil_present ? load_ceilings(root, policy) : CeilingEntry(Dict(), Dict())
        append!(
            all_diags,
            enforce_ceilings_vs_git_base(
                working_ceilings,
                base_ceilings,
                base_present,
                working_ceil_present,
                policy,
            ),
        )
        if working_ceil_present || base_present
            viol_counts =
                pre_filter_violation_counts === nothing ?
                count_violation_hits(all_diags) : pre_filter_violation_counts
            exp_counts = count_expect_lines(contexts)
            ceilings_for_counts = working_ceil_present ? working_ceilings : base_ceilings
            append!(
                all_diags,
                enforce_ceiling_ratchet(
                    viol_counts,
                    exp_counts,
                    ceilings_for_counts,
                    policy;
                    scope_paths = scope_paths,
                ),
            )
        end
    elseif working_ceil_present
        ceilings = load_ceilings(root, policy)
        viol_counts = count_violation_hits(all_diags)
        exp_counts = count_expect_lines(contexts)
        append!(
            all_diags,
            enforce_ceiling_ratchet(viol_counts, exp_counts, ceilings, policy; scope_paths = nothing),
        )
    end

    sources = Dict{String, String}(fc.parsed.path => fc.parsed.normalized for fc in contexts)
    for d in all_diags
        d.rule_id == MANIFEST_SYNC_RULE || continue
        d.path in keys(sources) && continue
        ap = joinpath(root, d.path)
        worktree_abspath_safe_to_read(root, ap) && isfile(ap) || continue
        sources[d.path] = normalize_source(read(ap, String))
    end
    attach_rule_fix!(all_diags, policy)
    assign_diagnostic_fingerprints!(all_diags, sources)

    all_diags = _unique_violations(all_diags)
    all_diags = sort(all_diags; by = diag_sort_key)

    empty_ceilings = CeilingEntry(
        Dict{String, Dict{String, Int}}(),
        Dict{String, Dict{String, Int}}(),
    )
    display_ceilings = working_ceil_present ? load_ceilings(root, policy) : empty_ceilings
    if working_ceil_present && get(kwargs, :diff_base, nothing) === nothing
        assign_ceiling_acceptance!(all_diags, display_ceilings, policy)
    end

    approval_by_review = get(kwargs, :approval_by_review, false)
    scount = count(d -> d.suppressed, all_diags)
    threshold, thr_source, baseline, baseline_src = resolve_exit_severity(
        policy;
        exit_severity = get(kwargs, :exit_severity, nothing),
    )
    exit = check_exit_code_review(all_diags, threshold, approval_by_review)
    vcount = if approval_by_review
        count_must_fix_violation_hits(all_diags)
    else
        count(is_violation_hit, all_diags)
    end
    below = Violation[
        d for d in all_diags if
            is_violation_hit(d) &&
            d.disposition != FindingDisposition.ACCEPTED_BY_CEILING &&
            !violation_counts_toward_exit(d, threshold)
    ]
    below_n = length(below)
    below_lvl, below_mixed = if below_n == 0
        nothing, false
    elseif all(d -> d.level == below[1].level, below)
        below[1].level, false
    else
        nothing, true
    end
    result = CheckResult(
        all_diags,
        true,
        exit,
        policy.config_source,
        scount,
        vcount;
        ceilings = display_ceilings,
        exit_severity = threshold,
        exit_severity_source = thr_source,
        baseline_exit_severity = baseline,
        baseline_exit_severity_source = baseline_src,
        below_threshold_count = below_n,
        below_threshold_level = below_lvl,
        below_threshold_mixed = below_mixed,
        git_executable = rt.executable,
        git_version = rt.version,
        config_notice = something(config_notice, ""),
        syntax_version = format_syntax_version(parse_syntax),
        syntax_version_source = syntax_source,
        approval_by_review = approval_by_review,
        files_tracked_checked = lint_set.tracked_count,
        files_untracked_checked = lint_set.untracked_count,
        files_skipped_not_in_worktree = lint_set.skipped_not_in_worktree,
    )
    return result, contexts
end

function run_check(root::AbstractString; kwargs...)
    kwargs = _normalize_check_inputs!(kwargs)
    return git_run_scope() do
        result, contexts = _run_check_pipeline(root; kwargs...)
        for fc in contexts
            fc.parse_error !== nothing && throw(fc.parse_error)
        end
        return result
    end
end

function run_check_pipeline(root::AbstractString; kwargs...)
    require_supported_platform!()
    kwargs = _normalize_check_inputs!(kwargs)
    return git_run_scope() do
        _run_check_pipeline(root; kwargs...)
    end
end

function ratchet_write!(
        root::AbstractString,
        result::CheckResult,
        contexts::Vector{FileContext};
        merge_scope::Bool = false,
        scope_paths::Set{String} = Set{String}(),
        policy::PolicyBundle,
    )
    path = _ceilings_path(root)
    reject_worktree_symlink_policy_file!(root, CEILINGS_REL)
    mkpath(dirname(path))
    viol_counts = _strip_forbid_ceiling_counts(count_violation_hits(result.violations), policy)
    exp_counts = _strip_forbid_ceiling_counts(count_expect_lines(contexts), policy)
    entry = if merge_scope
        base_entry = isfile(path) ? load_ceilings(root, policy) : CeilingEntry(Dict(), Dict())
        merge_ceiling_entry(base_entry, viol_counts, exp_counts, scope_paths)
    else
        CeilingEntry(viol_counts, exp_counts)
    end
    return write_ceilings_toml!(path, entry)
end
