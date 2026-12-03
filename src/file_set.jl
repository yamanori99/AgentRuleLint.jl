# Git-backed file set for plain `check` and `--diff` (#158): tracked plus untracked-not-ignored.

const CHECK_FILE_SET_FEATURE = "check"

struct LintFileSet
    paths::Vector{String}
    tracked_count::Union{Nothing, Int}
    untracked_count::Union{Nothing, Int}
    skipped_not_in_worktree::Int
end

"""Split git-listed paths from those with no readable file or symlink in the worktree."""
function _filter_paths_readable_in_worktree(root::AbstractString, paths::Vector{String})
    root = abspath(String(root))
    out = String[]
    skipped = 0
    for p in paths
        ap = joinpath(root, p)
        if islink(ap)
            push!(out, p)
        elseif isfile(ap) && worktree_path_safe_to_read(root, p)
            push!(out, p)
        else
            skipped += 1
        end
    end
    return out, skipped
end

function _parse_git_ls_files_z(bytes::AbstractVector{UInt8})
    isempty(bytes) && return String[]
    parts = split(String(bytes), '\0'; keepempty = false)
    return sort(unique(normalize_path.(parts)))
end

function _git_ls_files_z(root::AbstractString, args::AbstractString...; error_prefix::AbstractString)
    argv = String["ls-files", "-z"]
    append!(argv, collect(String, args))
    push!(argv, "--end-of-options")
    return read_git_cmd(root, argv...; error_prefix = error_prefix)
end

"""Tracked index paths under `root` (includes paths that match `.gitignore`)."""
function git_tracked_files(root::AbstractString)
    root = _git_root(root)
    prefix = "$CHECK_FILE_SET_FEATURE requires git: git ls-files failed for $(root)"
    bytes = try
        _git_ls_files_z(root, "--cached"; error_prefix = prefix)
    catch err
        err isa InterruptException && rethrow()
        err isa GitError && rethrow()
        throw(GitError("$prefix: $(format_error(err))"))
    end
    return _parse_git_ls_files_z(bytes)
end

"""Untracked, not-ignored paths under `root`."""
function git_untracked_not_ignored_files(root::AbstractString)
    root = _git_root(root)
    prefix = "$CHECK_FILE_SET_FEATURE requires git: git ls-files failed for $(root)"
    bytes = try
        _git_ls_files_z(root, "--others", "--exclude-standard"; error_prefix = prefix)
    catch err
        err isa InterruptException && rethrow()
        err isa GitError && rethrow()
        throw(GitError("$prefix: $(format_error(err))"))
    end
    return _parse_git_ls_files_z(bytes)
end

"""Tracked set for path-scoped checks; `false` when git cannot classify tracked vs untracked."""
function _tracked_set_for_classify(root::AbstractString)
    try
        return Set(git_tracked_files(root)), true
    catch err
        err isa InterruptException && rethrow()
        err isa GitError && return Set{String}(), false
        rethrow()
    end
end

function _classify_lint_paths(
        _root::AbstractString,
        paths::Vector{String},
        tracked_set::Set{String},
        project_regexes::Vector{Regex},
    )
    out = String[]
    n_tracked = 0
    n_untracked = 0
    for p in paths
        selected_for_lint(p, project_regexes) || continue
        push!(out, p)
        if p in tracked_set
            n_tracked += 1
        else
            n_untracked += 1
        end
    end
    return sort(unique(out)), n_tracked, n_untracked
end

"""Would-be-committed paths for plain `check` (git required)."""
function filter_files_excluded_paths(paths::Vector{String}, exclude_regexes::Vector{Regex})
    isempty(exclude_regexes) && return paths
    return String[p for p in paths if !path_matches_glob(p, exclude_regexes)]
end

function git_plain_lint_file_set(root::AbstractString, project_regexes::Vector{Regex})
    _git_feature_not_repository(root, CHECK_FILE_SET_FEATURE)
    root = _git_root(root)
    tracked = git_tracked_files(root)
    untracked = git_untracked_not_ignored_files(root)
    tracked_set = Set(tracked)
    combined = sort(unique(vcat(tracked, untracked)))
    filter!(p -> !startswith(p, "test/fixtures/"), combined)
    combined, n_skipped = _filter_paths_readable_in_worktree(root, combined)
    paths, n_tracked, n_untracked = _classify_lint_paths(root, combined, tracked_set, project_regexes)
    return LintFileSet(paths, n_tracked, n_untracked, n_skipped)
end

function _git_diff_entries_plus_untracked(root::AbstractString, base::AbstractString)
    entries = collect(git_diff_name_status(root, base))
    in_diff = Set(normalize_path(p) for (_, p) in entries)
    for p in git_untracked_not_ignored_files(root)
        p in in_diff && continue
        push!(entries, ('A', p))
        push!(in_diff, p)
    end
    entries = unique(entries)
    return sort(collect(entries); by = x -> (x[2], x[1]))
end

"""Would-be-committed paths for `--diff` (includes new untracked files as added)."""
function git_diff_lint_file_set(root::AbstractString, base::AbstractString, project_regexes::Vector{Regex})
    root = _git_root(root)
    base = verify_diff_base_ref(root, base)
    tracked = git_tracked_files(root)
    tracked_set = Set(tracked)
    combined = String[p for (st, p) in _git_diff_entries_plus_untracked(root, base) if st != 'D']
    in_diff = copy(combined)
    combined, n_skipped = _filter_paths_readable_in_worktree(root, combined)
    if n_skipped > 0
        kept = Set(combined)
        for p in in_diff
            p in kept && continue
            throw(SourceError("file not found: $p"))
        end
    end
    paths, n_tracked, n_untracked = _classify_lint_paths(root, combined, tracked_set, project_regexes)
    return LintFileSet(paths, n_tracked, n_untracked, n_skipped)
end

function git_diff_path_events_with_untracked(root::AbstractString, base::AbstractString)
    events = git_diff_path_events(root, base)
    seen = Set(normalize_path(ev.path) for ev in events)
    for p in git_untracked_not_ignored_files(root)
        p in seen && continue
        push!(events, DiffPathEvent('A', p, ""))
        push!(seen, p)
    end
    return events
end
