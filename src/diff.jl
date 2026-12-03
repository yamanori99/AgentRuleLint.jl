# Git-backed diff scope for `--diff` (first-parent / explicit base ref, fail-closed).

const DEFAULT_DIFF_BASE = "HEAD^1"

struct DiffFileContext
    path::String
    changed_lines::Set{Int}
    status::Char
end

struct DiffScope
    base_ref::String
    files::Vector{DiffFileContext}
end

"""Single path from `git diff --name-status` (rename/copy records both `path` and `old_path`)."""
struct DiffPathEvent
    status::Char
    path::String
    old_path::String
end

const _DIFF_NAME_STATUS_SINGLE = Set(['A', 'M', 'D', 'T'])
const _DIFF_NAME_STATUS_PAIR = Set(['R', 'C'])

function verify_diff_base_ref(root::AbstractString, base::AbstractString)
    root = _git_root(root)
    ref = String(base)
    spec = string(ref, "^{commit}")
    prefix = if ref == DEFAULT_DIFF_BASE
        "--diff requires git: diff base ref not available: HEAD^1 (shallow clone or single-parent HEAD)"
    else
        "--diff requires git: diff base ref not available: $ref"
    end
    try
        read_git_cmd(root, "rev-parse", "--verify", "--end-of-options", spec; error_prefix = prefix)
        return ref
    catch err
        err isa InterruptException && rethrow()
        err isa GitError && rethrow()
        throw(GitError("$prefix: $(format_error(err))"))
    end
end

function resolve_diff_base_arg(raw)
    raw === nothing && return nothing
    return strip(String(raw))
end

function _git_diff_name_status_cmd(root::AbstractString, base::AbstractString)
    return git_cmd(
        root,
        "-c",
        "diff.renames=true",
        "diff",
        "-z",
        "-M",
        "--no-ext-diff",
        "--no-textconv",
        "--text",
        "--name-status",
        "--end-of-options",
        base,
    )
end

"""Physical newline-delimited line count (`wc -l` semantics for trailing newline)."""
function _newline_delimited_line_count(payload::AbstractString)
    s = String(payload)
    isempty(s) && return 0
    n = count('\n', s)
    return endswith(s, '\n') ? n : n + 1
end

"""True when `relpath` is a symlink in the worktree (target is not followed)."""
function worktree_path_is_symlink(root::AbstractString, relpath::AbstractString)
    return islink(joinpath(root, relpath))
end

"""Symlink body as stored in git (the link text; no target dereference)."""
function read_worktree_symlink_text(ap::AbstractString)
    payload = String(readlink(ap))
    return endswith(payload, '\n') ? payload : payload * '\n'
end

"""True when lint may read file bytes at `link_path` (never through a symlink inode)."""
function worktree_path_safe_to_read(root::AbstractString, link_path::AbstractString)
    return !worktree_path_has_symlink_component(root, link_path)
end

"""True when lint may read file bytes at absolute path `ap` (never through a symlink inode)."""
function worktree_abspath_safe_to_read(root::AbstractString, ap::AbstractString)
    return worktree_path_safe_to_read(root, relpath(abspath(ap), abspath(root)))
end

function _worktree_repo_path_prefix(root_ap::AbstractString)
    return string(rstrip(abspath(root_ap), '/'), '/')
end

function _worktree_ap_in_repo(root_ap::AbstractString, ap::AbstractString)
    ap = abspath(ap)
    root_ap = abspath(root_ap)
    return ap == root_ap || startswith(ap, _worktree_repo_path_prefix(root_ap))
end

const _WORKTREE_SYMLINK_RESOLVE_MAX = 40

function _worktree_walk_path_physical(
        root_ap::AbstractString,
        base_ap::AbstractString,
        rel_path::AbstractString,
        visited::Union{Nothing, Set{String}} = nothing,
    )
    visited === nothing && (visited = Set{String}())
    rel = normalize_path(rel_path)
    isempty(rel) && return abspath(base_ap)
    parts = split(rel, '/'; keepempty = false)
    cur = abspath(base_ap)
    hops = 0
    for part in parts
        part == "." && continue
        if part == ".."
            cur = dirname(cur)
            !_worktree_ap_in_repo(root_ap, cur) && return nothing
            continue
        end
        cur = joinpath(cur, part)
        while islink(cur)
            hops += 1
            hops > _WORKTREE_SYMLINK_RESOLVE_MAX && return nothing
            cur = abspath(cur)
            cur in visited && return nothing
            push!(visited, cur)
            link_text = String(readlink(cur))
            cur = _worktree_walk_path_physical(root_ap, dirname(cur), link_text, visited)
            cur === nothing && return nothing
        end
        !_worktree_ap_in_repo(root_ap, cur) && return nothing
    end
    return abspath(cur)
end

function _worktree_physical_symlink_target_ap(root_ap::AbstractString, link_ap::AbstractString)
    islink(link_ap) || return nothing
    return _worktree_walk_path_physical(root_ap, dirname(link_ap), String(readlink(link_ap)))
end

"""Repo-relative target of a worktree symlink; `nothing` when the target is outside or unresolvable."""
function worktree_symlink_target_relpath(root::AbstractString, link_path::AbstractString)
    root_ap = abspath(root)
    ap = joinpath(root_ap, normalize_path(link_path))
    islink(ap) || return nothing
    target_ap = _worktree_physical_symlink_target_ap(root_ap, ap)
    target_ap === nothing && return nothing
    target_rel = Base.relpath(target_ap, root_ap)
    startswith(target_rel, "..") && return nothing
    return normalize_path(target_rel)
end

"""
    worktree_symlink_redundant_in_lint_set(root, relpath, path_set)

When a symlink points at another lint path that is a regular file, lint the target only.
"""
function worktree_symlink_redundant_in_lint_set(
        root::AbstractString,
        link_path::AbstractString,
        path_set::Set{String},
    )
    target = worktree_symlink_target_relpath(root, link_path)
    target === nothing && return false
    target in path_set || return false
    return worktree_path_safe_to_read(root, target)
end

function filter_redundant_worktree_symlinks!(paths::Vector{String}, root::AbstractString)
    path_set = Set(paths)
    filter!(p -> !worktree_symlink_redundant_in_lint_set(root, p, path_set), paths)
    return paths
end

"""Read lint file bytes without following symlink targets."""
function read_worktree_lint_bytes(root::AbstractString, link_path::AbstractString)
    ap = joinpath(abspath(root), String(link_path))
    !worktree_abspath_safe_to_read(root, ap) &&
        throw(SourceError("refusing to read through symlink: $link_path"))
    isdir(ap) && throw(SourceError("expected a regular file: $link_path"))
    !isfile(ap) && throw(SourceError("file not found: $link_path"))
    bytes = read(ap)
    isvalid(String, bytes) || throw(SourceError("file is not valid UTF-8: $link_path"))
    return bytes
end

function read_worktree_lint_string(root::AbstractString, link_path::AbstractString)
    return String(read_worktree_lint_bytes(root, link_path))
end

"""Source text for display (symlink link text when `link_path` is a symlink)."""
function read_worktree_display_source(root::AbstractString, link_path::AbstractString)
    ap = joinpath(abspath(root), String(link_path))
    if islink(ap)
        return normalize_source(read_worktree_symlink_text(ap))
    end
    worktree_path_safe_to_read(root, link_path) && isfile(ap) ||
        return ""
    return normalize_source(String(read(ap)))
end

"""Changed lines for a destination path present on disk (status `A` / `R` / `C`)."""
function _whole_destination_changed_lines(root::AbstractString, path::AbstractString)
    ap = joinpath(root, path)
    if islink(ap)
        n = _newline_delimited_line_count(read_worktree_symlink_text(ap))
        return Set{Int}(1:max(n, 1))
    end
    if worktree_abspath_safe_to_read(root, ap) && isfile(ap)
        n = _newline_delimited_line_count(read(ap, String))
        return Set{Int}(1:max(n, 1))
    end
    return Set{Int}()
end

function _parse_diff_name_status_z(parts::Vector{SubString{String}})
    i = 1
    singles = Tuple{Char, String}[]
    events = DiffPathEvent[]
    while i <= length(parts)
        status = String(parts[i])
        isempty(status) &&
            throw(GitError("malformed git diff name-status: empty status entry"))
        st = status[1]
        i += 1
        if st in _DIFF_NAME_STATUS_PAIR
            i + 1 > length(parts) &&
                throw(GitError("truncated git diff name-status record for status '$status'"))
            oldp = normalize_path(parts[i])
            newp = normalize_path(parts[i + 1])
            i += 2
            push!(singles, (st, newp))
            push!(events, DiffPathEvent(st, newp, oldp))
        elseif st in _DIFF_NAME_STATUS_SINGLE
            i > length(parts) &&
                throw(GitError("truncated git diff name-status record for status '$status'"))
            path = normalize_path(parts[i])
            i += 1
            push!(singles, (st, path))
            push!(events, DiffPathEvent(st, path, ""))
        else
            throw(GitError("unknown git diff name-status '$status'"))
        end
    end
    singles = unique(singles)
    return singles, events
end

function _parse_diff_name_status_payload(payload::AbstractString)
    parts = split(String(payload), '\0'; keepempty = false)
    singles, _ = _parse_diff_name_status_z(parts)
    return singles
end

function _parse_diff_path_events_payload(payload::AbstractString)
    parts = split(String(payload), '\0'; keepempty = false)
    _, events = _parse_diff_name_status_z(parts)
    return events
end

function git_diff_name_status(root::AbstractString, base::AbstractString)
    root = _git_root(root)
    base = verify_diff_base_ref(root, base)
    cmd = _git_diff_name_status_cmd(root, base)
    prefix = "--diff requires git: git diff failed for base=$(base)"
    bytes = try
        _read_git_cmd(cmd; error_prefix = prefix)
    catch err
        err isa InterruptException && rethrow()
        err isa GitError && rethrow()
        throw(GitError("$prefix: $(format_error(err))"))
    end
    isempty(bytes) && return Tuple{Char, String}[]
    return _parse_diff_name_status_payload(String(bytes))
end

function git_diff_path_events(root::AbstractString, base::AbstractString)
    root = _git_root(root)
    base = verify_diff_base_ref(root, base)
    cmd = _git_diff_name_status_cmd(root, base)
    prefix = "--diff requires git: git diff failed for base=$(base)"
    bytes = try
        _read_git_cmd(cmd; error_prefix = prefix)
    catch err
        err isa InterruptException && rethrow()
        err isa GitError && rethrow()
        throw(GitError("$prefix: $(format_error(err))"))
    end
    isempty(bytes) && return DiffPathEvent[]
    return _parse_diff_path_events_payload(String(bytes))
end

const _HUNK_RE = r"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@"

function _parse_unified_hunk_stats(body::AbstractString)
    lines = Set{Int}()
    nhunks = 0
    old_sum = 0
    new_sum = 0
    for line in split(body, '\n'; keepempty = false)
        m = match(_HUNK_RE, line)
        m === nothing && continue
        nhunks += 1
        cap_old_len = m.captures[2]
        old_len = cap_old_len === nothing ? 1 : parse(Int, cap_old_len)
        cap_new_start = m.captures[3]
        cap_new_start === nothing && continue
        new_start = parse(Int, cap_new_start)
        cap_new_len = m.captures[4]
        new_len = cap_new_len === nothing ? 1 : parse(Int, cap_new_len)
        old_sum += old_len
        new_sum += new_len
        new_len > 0 || continue
        for ln in new_start:(new_start + new_len - 1)
            push!(lines, ln)
        end
    end
    return (; lines, nhunks, old_sum, new_sum)
end

"""Count `+`/`-` content lines inside `@@` hunks (lines before the first hunk are skipped)."""
function _unified_hunk_content_line_totals(body::AbstractString)
    add = 0
    del = 0
    in_hunk = false
    for line in split(String(body), '\n'; keepempty = false)
        if startswith(line, "@@")
            in_hunk = true
            continue
        end
        in_hunk || continue
        startswith(line, "+") && (add += 1; continue)
        startswith(line, "-") && (del += 1; continue)
    end
    return add, del
end

function _parse_unified_hunks(body::AbstractString)
    return _parse_unified_hunk_stats(body).lines
end

"""One `@@` hunk from unified diff output (`git diff -U0`)."""
struct UnifiedDiffHunk
    old_start::Int
    old_len::Int
    new_start::Int
    new_len::Int
end

"""
    _parse_unified_diff_hunks(body) -> (Vector{UnifiedDiffHunk}, Union{Nothing,String})

Parse hunk headers and the first removed line (`-`, not `---`) across the diff.
"""
function _parse_unified_diff_hunks(body::AbstractString)
    hunks = UnifiedDiffHunk[]
    first_removed = nothing
    lines = split(String(body), '\n'; keepempty = false)
    i = 1
    while i <= length(lines)
        m = match(_HUNK_RE, lines[i])
        if m === nothing
            i += 1
            continue
        end
        cap_old_start = m.captures[1]
        cap_old_start === nothing && (i += 1; continue)
        old_start = parse(Int, cap_old_start)
        cap_old = m.captures[2]
        old_len = cap_old === nothing ? 1 : parse(Int, cap_old)
        cap_new_start = m.captures[3]
        cap_new_start === nothing && (i += 1; continue)
        new_start = parse(Int, cap_new_start)
        cap_new = m.captures[4]
        new_len = cap_new === nothing ? 1 : parse(Int, cap_new)
        i += 1
        while i <= length(lines)
            line = lines[i]
            if match(_HUNK_RE, line) !== nothing
                break
            end
            if startswith(line, "-") && !startswith(line, "---")
                removed = strip(String(line[2:end]))
                first_removed === nothing && (first_removed = removed)
            end
            i += 1
        end
        push!(hunks, UnifiedDiffHunk(old_start, old_len, new_start, new_len))
    end
    return hunks, first_removed
end

"""First hunk of a unified diff as display lines (`@@`, `+`, `-`; policy-free)."""
function first_hunk_diff_preview(body::AbstractString)
    lines = split(String(body), '\n'; keepempty = false)
    out = String[]
    in_hunk = false
    for line in lines
        if match(_HUNK_RE, line) !== nothing
            !isempty(out) && break
            push!(out, line)
            in_hunk = true
            continue
        end
        in_hunk || continue
        if (startswith(line, "+") && !startswith(line, "+++")) ||
                (startswith(line, "-") && !startswith(line, "---")) ||
                startswith(line, " ") ||
                startswith(line, "\\")
            push!(out, line)
        end
    end
    return join(out, '\n')
end

const _PROTECTED_PATH_DIFF_MAX_RANGES = 5

function _protected_path_deletion_anchor(h::UnifiedDiffHunk, head_lines::Int, base_lines::Int)
    at_eof = (h.old_start + h.old_len - 1) >= base_lines
    at_eof && return max(1, head_lines)
    return min(h.new_start + 1, head_lines)
end

function _protected_path_anchor_line(
        hunks::Vector{UnifiedDiffHunk},
        head_lines::Int,
        base_lines::Int,
    )
    for h in hunks
        h.new_len > 0 && return h.new_start
    end
    isempty(hunks) && return 1
    return _protected_path_deletion_anchor(first(hunks), head_lines, base_lines)
end

function _format_new_side_hunk_ranges(
        hunks::Vector{UnifiedDiffHunk},
        head_lines::Int,
        base_lines::Int;
        max_ranges::Int = _PROTECTED_PATH_DIFF_MAX_RANGES,
    )
    total = length(hunks)
    shown = min(total, max_ranges)
    parts = String[]
    for j in 1:shown
        h = hunks[j]
        if h.new_len == 0
            push!(parts, string(_protected_path_deletion_anchor(h, head_lines, base_lines)))
        elseif h.new_len == 1
            push!(parts, string(h.new_start))
        else
            push!(parts, "$(h.new_start):$(h.new_start + h.new_len - 1)")
        end
    end
    extra = total > max_ranges ? total - max_ranges : 0
    return join(parts, ", "), extra
end

function _numstat_line_binary(line::AbstractString)
    parts = split(String(line), '\t'; limit = 3)
    length(parts) >= 2 || return false
    return parts[1] == "-" && parts[2] == "-"
end

function _numstat_add_del(line::AbstractString)
    line = String(line)
    _numstat_line_binary(line) && return (0, 0)
    parts = split(line, '\t'; limit = 3)
    length(parts) >= 2 ||
        throw(GitError("malformed git diff --numstat line: $(repr(line))"))
    added = tryparse(Int, parts[1])
    deleted = tryparse(Int, parts[2])
    (added === nothing || deleted === nothing) &&
        throw(GitError("malformed git diff --numstat line: $(repr(line))"))
    return added, deleted
end

"""Sum add/del for a single-path or full `--numstat` payload (one or more lines)."""
function _numstat_totals(payload::AbstractString)
    added = 0
    deleted = 0
    any_binary = false
    for line in split(String(payload), '\n'; keepempty = false)
        _numstat_line_binary(line) && (any_binary = true; continue)
        a, d = _numstat_add_del(line)
        added += a
        deleted += d
    end
    return added, deleted, any_binary
end

function _numstat_line_from_stats(stats::AbstractString, path::AbstractString)
    parts = split(String(stats), '\t'; limit = 3)
    length(parts) >= 2 ||
        throw(GitError("malformed git diff --numstat -z stats: $(repr(stats))"))
    return parts[1] * "\t" * parts[2] * "\t" * normalize_path(path)
end

"""
Parse `git diff -z --numstat -M` into path → `add\\tdel\\tpath` lines (keys match name-status paths).
Rename/copy records use `add\\tdel\\t\\0old\\0new`.
"""
function _parse_numstat_z_by_path(payload::AbstractString)
    parts = split(String(payload), '\0'; keepempty = false)
    out = Dict{String, String}()
    i = 1
    while i <= length(parts)
        rec = String(parts[i])
        tabs = split(rec, '\t'; limit = 3)
        length(tabs) >= 2 ||
            throw(GitError("malformed git diff --numstat -z record: $(repr(rec))"))
        if length(tabs) >= 3 && !isempty(tabs[3])
            path = normalize_path(tabs[3])
            _numstat_add_del(rec) # validate
            out[path] = rec
            i += 1
        else
            i + 2 > length(parts) &&
                throw(GitError("truncated git diff --numstat -z rename/copy record"))
            oldp = normalize_path(parts[i + 1])
            newp = normalize_path(parts[i + 2])
            line_new = _numstat_line_from_stats(rec, newp)
            line_old = _numstat_line_from_stats(rec, oldp)
            _numstat_add_del(line_new)
            out[newp] = line_new
            out[oldp] = line_old
            i += 3
        end
    end
    return out
end

function _diff_has_unified_hunk(body::AbstractString)
    for line in split(body, '\n'; keepempty = false)
        match(_HUNK_RE, line) === nothing || return true
    end
    return false
end

function _diff_has_content_delta(body::AbstractString)
    for line in split(body, '\n'; keepempty = false)
        (startswith(line, "+") && !startswith(line, "+++")) && return true
        (startswith(line, "-") && !startswith(line, "---")) && return true
    end
    return false
end

"""Unified diff has mode metadata only (no `@@` hunks)."""
function _diff_mode_only_metadata(body::AbstractString)
    _diff_has_unified_hunk(body) && return false
    for line in split(body, '\n'; keepempty = false)
        startswith(line, "old mode ") && return true
        startswith(line, "new mode ") && return true
    end
    return false
end

"""Unified diff has rename/copy metadata only (no content `+`/`-` lines)."""
function _diff_pure_rename_copy_metadata(body::AbstractString)
    _diff_has_unified_hunk(body) && return false
    _diff_has_content_delta(body) && return false
    for line in split(body, '\n'; keepempty = false)
        occursin("rename from", line) && return true
        occursin("rename to", line) && return true
        startswith(line, "copy from") && return true
        startswith(line, "copy to") && return true
        startswith(line, "similarity index ") && return true
    end
    return false
end

function _git_diff_path_args(path_status::Char, path::AbstractString, old_path::AbstractString)
    p = normalize_path(path)
    if path_status in _DIFF_NAME_STATUS_PAIR
        o = normalize_path(old_path)
        !isempty(o) || throw(GitError("git diff path pairing missing old path for status=$(path_status) path=$(p)"))
        return [o, p]
    end
    return [p]
end

function _git_diff_probe_numstat_cmd(
        root::AbstractString,
        base::AbstractString;
        path_status::Char = 'M',
        path = nothing,
        old_path::AbstractString = "",
    )
    args = String[
        "-c",
        "diff.renames=true",
        "diff",
        "-z",
        "-M",
        "--numstat",
        "--no-ext-diff",
        "--no-textconv",
    ]
    append!(args, ["--end-of-options", base])
    if path !== nothing
        append!(args, ["--"])
        append!(args, _git_diff_path_args(path_status, String(path), old_path))
    end
    return git_cmd(root, args...)
end

function _git_diff_unified_cmd(
        root::AbstractString,
        base::AbstractString,
        path_status::Char,
        path::AbstractString,
        old_path::AbstractString,
    )
    args = String[
        "-c",
        "diff.renames=true",
        "diff",
        "-U0",
        "-M",
        "--no-color",
        "--no-ext-diff",
        "--no-textconv",
        "--text",
        "--end-of-options",
        base,
        "--",
    ]
    append!(args, _git_diff_path_args(path_status, path, old_path))
    return git_cmd(root, args...)
end

function _git_diff_probe_numstat_map(root::AbstractString, base::AbstractString, prefix::AbstractString)
    probe_bytes = try
        _read_git_cmd(_git_diff_probe_numstat_cmd(root, base); error_prefix = prefix)
    catch err
        err isa InterruptException && rethrow()
        err isa GitError && rethrow()
        throw(GitError("$prefix: $(format_error(err))"))
    end
    return _parse_numstat_z_by_path(String(probe_bytes))
end

function _probe_numstat_line_for_path(
        probe_map::Dict{String, String},
        path::AbstractString,
        require_present::Bool,
    )
    p = normalize_path(path)
    if require_present
        haskey(probe_map, p) ||
            throw(GitError("git diff numstat probe missing path=$(p) (fail closed)"))
    end
    probe_line = get(probe_map, p, "")
    return isempty(probe_line) ? "" : probe_line * "\n"
end

"""
    _changed_lines_from_diff_output(body, numstat_probe, path) -> Set{Int}

Parse `git diff -U0 --text` into new-side line numbers. Hunk header totals must match
`+`/`-` lines in the same unified output. `numstat_probe` is default-context
`git diff --numstat` without `--text` (binary paths use `-\\t-\\t`).
"""
function _changed_lines_from_diff_output(
        body::AbstractString,
        numstat_probe::AbstractString,
        path::AbstractString,
    )
    body = String(body)
    path = String(path)
    stats = _parse_unified_hunk_stats(body)
    lines = stats.lines
    add, del = _unified_hunk_content_line_totals(body)
    _, _, probe_binary = _numstat_totals(numstat_probe)
    if probe_binary && isempty(lines)
        throw(GitError("git diff numstat probe binary for path=$(path) (fail closed)"))
    end
    if stats.nhunks > 0
        if stats.new_sum != add || stats.old_sum != del
            throw(
                GitError(
                    "git diff hunk line counts disagree with diff content for path=$(path): " *
                        "hunks new=$(stats.new_sum) old=$(stats.old_sum); " *
                        "content add=$(add) del=$(del)",
                ),
            )
        end
        return lines
    end
    _diff_mode_only_metadata(body) && return lines
    _diff_pure_rename_copy_metadata(body) && return lines
    # Orphan `+`/`-` without `@@` hunks: hunk-only counters stay zero; use metadata scan.
    _diff_has_content_delta(body) &&
        throw(GitError("git diff produced no changed lines for path=$(path) (fail closed)"))
    return lines
end

function _git_diff_path_raw(
        root::AbstractString,
        base::AbstractString,
        relpath::AbstractString;
        numstat_probe_map = nothing,
        path_status::Char = 'M',
        old_path::AbstractString = "",
    )
    root = _git_root(root)
    base = verify_diff_base_ref(root, base)
    path = normalize_path(relpath)
    unified = _git_diff_unified_cmd(root, base, path_status, path, old_path)
    prefix = "--diff requires git: git diff failed for base=$(base) path=$(path)"
    body = try
        String(_read_git_cmd(unified; error_prefix = prefix))
    catch err
        err isa InterruptException && rethrow()
        err isa GitError && rethrow()
        throw(GitError("$prefix: $(format_error(err))"))
    end
    require_probe = path_status in ('M', 'R', 'C')
    numstat_probe = if numstat_probe_map === nothing
        raw_probe = try
            String(
                _read_git_cmd(
                    _git_diff_probe_numstat_cmd(
                        root,
                        base;
                        path = path,
                        path_status = path_status,
                        old_path = old_path,
                    );
                    error_prefix = prefix,
                ),
            )
        catch err
            err isa InterruptException && rethrow()
            err isa GitError && rethrow()
            throw(GitError("$prefix: $(format_error(err))"))
        end
        pmap = _parse_numstat_z_by_path(raw_probe)
        _probe_numstat_line_for_path(pmap, path, require_probe)
    else
        _probe_numstat_line_for_path(numstat_probe_map, path, require_probe)
    end
    return body, numstat_probe, path
end

function git_diff_changed_lines(
        root::AbstractString,
        base::AbstractString,
        relpath::AbstractString;
        numstat_probe_map = nothing,
        path_status::Char = 'M',
        old_path::AbstractString = "",
    )
    body, numstat_probe, path = _git_diff_path_raw(
        root,
        base,
        relpath;
        numstat_probe_map = numstat_probe_map,
        path_status = path_status,
        old_path = old_path,
    )
    return _changed_lines_from_diff_output(body, numstat_probe, path)
end

"""
    git_diff_protected_path_detail(root, base, relpath; path_status, old_path)

Unified diff hunks and numstat totals for `protected-paths` excerpts (fail-closed like `git_diff_changed_lines`).
"""
function git_diff_protected_path_detail(
        root::AbstractString,
        base::AbstractString,
        relpath::AbstractString;
        path_status::Char = 'M',
        old_path::AbstractString = "",
        numstat_probe_map = nothing,
    )
    body, numstat_probe, path = _git_diff_path_raw(
        root,
        base,
        relpath;
        numstat_probe_map = numstat_probe_map,
        path_status = path_status,
        old_path = old_path,
    )
    _changed_lines_from_diff_output(body, numstat_probe, path)
    hunks, first_removed_raw = _parse_unified_diff_hunks(body)
    first_removed = first_removed_raw === nothing ? nothing : String(first_removed_raw)
    stats = _parse_unified_hunk_stats(body)
    add = stats.new_sum
    del = stats.old_sum
    preview = first_hunk_diff_preview(body)
    return (; hunks, first_removed, add, del, diff_preview = preview)
end

function build_diff_scope(root::AbstractString, base::AbstractString)
    root = _git_root(root)
    base = verify_diff_base_ref(root, base)
    events = git_diff_path_events_with_untracked(root, base)
    old_path_for = Dict{String, String}()
    for ev in events
        ev.status in _DIFF_NAME_STATUS_PAIR && (old_path_for[ev.path] = ev.old_path)
    end
    entries = unique(Tuple{Char, String}[(ev.status, ev.path) for ev in events])
    prefix = "--diff requires git: git diff failed for base=$(base)"
    probe_map = _git_diff_probe_numstat_map(root, base, prefix)
    files = DiffFileContext[]
    for (st, path) in entries
        if st == 'D'
            push!(files, DiffFileContext(path, Set{Int}(), st))
            continue
        end
        old_path = get(old_path_for, path, "")
        ap = joinpath(root, path)
        use_symlink_scope = islink(ap)
        lines = if use_symlink_scope
            _whole_destination_changed_lines(root, path)
        elseif st == 'A'
            _whole_destination_changed_lines(root, path)
        elseif st in ('R', 'C')
            git_diff_changed_lines(
                root,
                base,
                path;
                numstat_probe_map = probe_map,
                path_status = st,
                old_path = old_path,
            )
            _whole_destination_changed_lines(root, path)
        else
            git_diff_changed_lines(
                root,
                base,
                path;
                numstat_probe_map = probe_map,
                path_status = st,
                old_path = old_path,
            )
        end
        push!(files, DiffFileContext(path, lines, st))
    end
    return DiffScope(base, files)
end

function resolve_diff_paths(root::AbstractString; base = nothing, explicit_paths = String[])
    isempty(explicit_paths) || return normalize_path.(explicit_paths)
    base === nothing && return String[]
    return [p for (st, p) in _git_diff_entries_plus_untracked(root, base) if st != 'D']
end

function diff_path_status(scope::DiffScope, relpath::AbstractString)
    path = normalize_path(relpath)
    for f in scope.files
        f.path == path && return f.status
    end
    return '\0'
end

function diff_changed_lines(scope::DiffScope, relpath::AbstractString)
    path = normalize_path(relpath)
    for f in scope.files
        f.path == path && return f.changed_lines
    end
    return Set{Int}()
end

function violation_on_changed_lines(d::Violation, changed::Set{Int})
    isempty(changed) && return false
    for ln in d.span.start_line:d.span.end_line
        ln in changed && return true
    end
    return d.anchor_line in changed
end

function _test_integrity_suite_incomplete_on_diff(d::Violation, scope::DiffScope)
    !is_analysis_incomplete(d) && return false
    occursin("(test-integrity)", d.message) || return false
    p = normalize_path(d.path)
    startswith(p, "test/") || return false
    st = diff_path_status(scope, p)
    st in ('A', 'M', 'R', 'C') && return true
    p != "test/runtests.jl" && return false
    for f in scope.files
        f.status in ('A', 'M', 'R', 'C') || continue
        startswith(normalize_path(f.path), "test/") && return true
    end
    return false
end

function _test_integrity_assertion_ratchet_on_diff(d::Violation, scope::DiffScope)
    d.rule_id != "test-integrity" && return false
    occursin("assertion count decreased", d.message) || return false
    p = normalize_path(d.path)
    p != "test/runtests.jl" && !startswith(p, "test/") && return false
    st = diff_path_status(scope, p)
    st in ('A', 'M', 'R', 'C') && return true
    for f in scope.files
        f.status in ('A', 'M', 'R', 'C') || continue
        startswith(normalize_path(f.path), "test/") && return true
    end
    return false
end

function _test_integrity_deleted_on_diff(d::Violation, scope::DiffScope, path_events::Vector{DiffPathEvent})
    d.rule_id != "test-integrity" && return false
    d.expect_status != ExpectStatus.DELETED_TEST && return false
    p = normalize_path(d.path)
    p != "test/runtests.jl" && !startswith(p, "test/") && return false
    st = diff_path_status(scope, d.path)
    st == 'D' && return true
    for ev in path_events
        ev.status == 'R' || continue
        normalize_path(ev.old_path) == p && return true
    end
    return false
end

struct DiffViolationFilterStats
    dropped_off_changed_lines::Int
    dropped_deleted_path::Int
end

DiffViolationFilterStats() = DiffViolationFilterStats(0, 0)

function filter_diff_violations!(
        diags::Vector{Violation},
        scope::DiffScope,
        path_events::Vector{DiffPathEvent} = DiffPathEvent[],
    )
    out = Violation[]
    stats = DiffViolationFilterStats()
    for d in diags
        st = diff_path_status(scope, d.path)
        if st == 'D'
            if _test_integrity_deleted_on_diff(d, scope, path_events)
                push!(out, d)
            else
                stats = DiffViolationFilterStats(
                    stats.dropped_off_changed_lines,
                    stats.dropped_deleted_path + 1,
                )
            end
            continue
        end
        if _test_integrity_deleted_on_diff(d, scope, path_events)
            push!(out, d)
            continue
        end
        violation_is_file_level(d) && (push!(out, d); continue)
        _test_integrity_assertion_ratchet_on_diff(d, scope) && (push!(out, d); continue)
        _test_integrity_suite_incomplete_on_diff(d, scope) && (push!(out, d); continue)
        changed = diff_changed_lines(scope, d.path)
        if violation_on_changed_lines(d, changed)
            push!(out, d)
        else
            stats = DiffViolationFilterStats(stats.dropped_off_changed_lines + 1, stats.dropped_deleted_path)
        end
    end
    return out, stats
end
