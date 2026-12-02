"""UTC timestamp in filenames: `YYYYMMDDTHHMMSSZ` (no colons)."""
const RUN_LOG_FILENAME_TIME_FORMAT = r"^\d{8}T\d{6}Z$"

"""Short git ref prefix in run log filenames (7 hex chars)."""
const RUN_LOG_HEAD_SHORT_LEN = 7

struct RunLogInstant
    year::Int
    month::Int
    day::Int
    hour::Int
    minute::Int
    second::Int
end

function _civil_from_days(z::Int)
    z = z + 719468
    era = (z >= 0 ? z : z - 146096) ÷ 146097
    doe = z - era * 146097
    yoe = (doe - doe ÷ 1460 + doe ÷ 36524 - doe ÷ 146096) ÷ 365
    y = yoe + era * 400
    doy = doe - (365 * yoe + yoe ÷ 4 - yoe ÷ 100)
    mp = (5 * doy + 2) ÷ 153
    d = doy - (153 * mp + 2) ÷ 5 + 1
    m = mp + if mp < 10
        3
    else
        -9
    end
    y = y + (m <= 2)
    return y, m, d
end

function _utc_instant_from_unix(t::Float64)
    sec = Int64(floor(t))
    days, rem_sec = divrem(sec, 86400)
    y, m, d = _civil_from_days(Int(days))
    h = rem_sec ÷ 3600
    mi = (rem_sec % 3600) ÷ 60
    s = rem_sec % 60
    return y, m, d, Int(h), Int(mi), Int(s)
end

function run_log_now_utc()
    y, m, d, h, mi, s = _utc_instant_from_unix(time())
    return RunLogInstant(y, m, d, h, mi, s)
end

function _pad2(n::Int)
    return n < 10 ? "0$n" : string(n)
end

function run_log_filename_stamp(t::RunLogInstant)
    return string(t.year, _pad2(t.month), _pad2(t.day), 'T', _pad2(t.hour), _pad2(t.minute), _pad2(t.second), 'Z')
end

function run_log_started_at_rfc3339(t::RunLogInstant)
    return "$(t.year)-$(_pad2(t.month))-$(_pad2(t.day))T$(_pad2(t.hour)):$(_pad2(t.minute)):$(_pad2(t.second))Z"
end

"""Prefix for invocation argv paths that are not under the repository root."""
const RUN_LOG_OUTSIDE_REPO_ARGV_PREFIX = "<outside>/"

const RUN_LOG_MAX_FILENAME_COLLISIONS = 1000

"""errno value when `open(2)` with `O_EXCL` finds an existing path (Linux and macOS)."""
const RUN_LOG_ERRNO_EEXIST = 17

function run_log_filename_stem(t::RunLogInstant, head_short::String)
    return "$(run_log_filename_stamp(t))-$(head_short)"
end

function _run_log_exclusive_open_flags()
    if Sys.isapple()
        return 0x0001 | 0x0200 | 0x0800
    end
    return 0x0001 | 0x0040 | 0x0080
end

"""
Create a run-log file exclusively via POSIX `open(2)` (`O_WRONLY|O_CREAT|O_EXCL`, see `man 2 open`),
returning a Julia `IO` from `fdio`. Fails with `SystemError` and `errno == RUN_LOG_ERRNO_EEXIST` when
the path already exists (no overwrite).
"""
function _run_log_open_exclusive_io(path::AbstractString)
    flags = _run_log_exclusive_open_flags()
    fd = ccall(:open, Cint, (Cstring, Cint, Cuint), String(path), flags, 0o644)
    fd == -1 && throw(SystemError("open run log exclusive", Libc.errno()))
    return fdio(fd)
end

function _run_log_errno_taken(err)::Bool
    return err isa SystemError && err.errnum == RUN_LOG_ERRNO_EEXIST
end

function _run_log_candidate_names(stem::AbstractString)
    out = String[]
    for n in 0:RUN_LOG_MAX_FILENAME_COLLISIONS
        push!(out, n == 0 ? "$stem.jsonl" : "$stem-$n.jsonl")
    end
    return out
end

function _path_under_repo(root::AbstractString, ap::AbstractString)
    r = abspath(String(root))
    p = abspath(String(ap))
    length(p) >= length(r) || return false
    p[1:length(r)] == r || return false
    return length(p) == length(r) || p[length(r) + 1] in ('/', '\\')
end

function _run_log_path_token(root::AbstractString, raw::AbstractString)
    s = String(raw)
    startswith(s, "-") && return s
    if occursin('/', s) || occursin('\\', s) || endswith(lowercase(s), ".toml") ||
            endswith(lowercase(s), ".jl") || isabspath(s)
        return relativize_invocation_path(root, s)
    end
    return s
end

"""
    relativize_invocation_path(root, path) -> String

Repo-relative path for run log argv; paths outside the repo become
`RUN_LOG_OUTSIDE_REPO_ARGV_PREFIX` plus the basename only (no home or absolute paths).
"""
function relativize_invocation_path(root::AbstractString, raw::AbstractString)
    root = abspath(String(root))
    s = String(raw)
    if !ispath(s) && !isabspath(s)
        norm = normalize_path(s)
        return norm
    end
    ap = abspath(s)
    _path_under_repo(root, ap) || return RUN_LOG_OUTSIDE_REPO_ARGV_PREFIX * basename(ap)
    return normalize_path(relpath(ap, root))
end

function relativize_check_argv(root::AbstractString, argv::Vector{String})
    out = String[]
    i = 1
    while i <= length(argv)
        a = argv[i]
        if a in ("--config", "--output") && i + 1 <= length(argv)
            push!(out, a)
            push!(out, _run_log_path_token(root, argv[i + 1]))
            i += 2
            continue
        elseif startswith(a, "--config=")
            val = a[(length("--config=") + 1):end]
            push!(out, "--config=" * _run_log_path_token(root, val))
        elseif startswith(a, "--output=")
            val = a[(length("--output=") + 1):end]
            push!(out, "--output=" * _run_log_path_token(root, val))
        elseif startswith(a, "-")
            push!(out, a)
        else
            push!(out, a == "check" ? a : _run_log_path_token(root, a))
        end
        i += 1
    end
    return out
end

function run_log_enabled(policy::PolicyBundle)
    return policy.run_log !== nothing
end

function git_head_short_sha(root::AbstractString)
    root = abspath(String(root))
    prefix = "run log requires git: failed to resolve HEAD"
    short = strip(
        String(
            read_git_cmd(
                root,
                "rev-parse",
                "--short=$(RUN_LOG_HEAD_SHORT_LEN)",
                "--end-of-options",
                "HEAD";
                error_prefix = prefix,
            ),
        ),
    )
    return short
end

function git_worktree_dirty(root::AbstractString)
    root = abspath(String(root))
    prefix = "run log requires git: failed to read working tree status"
    out = strip(
        String(read_git_cmd(root, "status", "--porcelain", "--end-of-options"; error_prefix = prefix)),
    )
    return !isempty(out)
end

function resolve_run_log_dir(root::AbstractString, policy::PolicyBundle)
    cfg = policy.run_log::RunLogConfig
    dir_rel = cfg.directory
    return joinpath(abspath(String(root)), dir_rel)
end

function _error_class_name(err)::Union{Nothing, String}
    err isa ConfigError && return "ConfigError"
    err isa GitError && return "GitError"
    err isa SourceError && return "SourceError"
    err isa InternalError && return "InternalError"
    err isa ArgumentError && return "ArgumentError"
    return nothing
end

function _minimal_run_log_result(
        exit_code::Int;
        complete::Bool,
        config_source::ConfigSource = ConfigSource(),
    )
    rt = git_runtime()
    git_exec = rt.executable
    git_ver = rt.version
    return CheckResult(
        Violation[],
        complete,
        exit_code,
        config_source,
        0,
        0;
        git_executable = git_exec,
        git_version = git_ver,
    )
end

"""
    collect_run_log_metadata(root, argv, started_at; diff_base = nothing, error_class = nothing)

Build metadata for a run log header; raises `ConfigError` when argv paths cannot be relativized.
"""
function collect_run_log_metadata(
        root::AbstractString,
        argv::Vector{String},
        started_at::RunLogInstant;
        diff_base = nothing,
        error_class::Union{Nothing, String} = nothing,
    )
    root = abspath(String(root))
    rel_argv = relativize_check_argv(root, argv)
    head_sha = git_resolve_commit_sha(root, "HEAD")
    head_short = git_head_short_sha(root)
    dirty = git_worktree_dirty(root)
    diff_ref = diff_base === nothing ? nothing : String(diff_base)
    diff_sha = nothing
    if diff_ref !== nothing
        try
            diff_sha = git_resolve_commit_sha(root, diff_ref)
        catch err
            err isa InterruptException && rethrow()
            err isa GitError || rethrow(err)
        end
    end
    return (
        meta = RunLogMetadata(
            rel_argv,
            diff_ref,
            diff_sha,
            head_sha,
            run_log_started_at_rfc3339(started_at),
            dirty,
            error_class,
        ),
        head_short = head_short,
    )
end

function write_run_log_file!(
        root::AbstractString,
        policy::PolicyBundle,
        result::CheckResult,
        meta::RunLogMetadata,
        started_at::RunLogInstant,
        head_short::AbstractString,
    )
    run_log_enabled(policy) || return nothing
    root = abspath(String(root))
    log_dir = resolve_run_log_dir(root, policy)
    try
        mkpath(log_dir)
    catch err
        err isa InterruptException && rethrow()
        rel = policy.run_log === nothing ? log_dir : policy.run_log.directory
        throw(ConfigError("run log: cannot create directory $rel: $(format_error(err))"))
    end
    text = format_run_log_json(result, meta)
    stem = run_log_filename_stem(started_at, String(head_short))
    last_rel = stem * ".jsonl"
    for fname in _run_log_candidate_names(stem)
        ap = joinpath(log_dir, fname)
        last_rel = relpath(ap, root)
        try
            io = _run_log_open_exclusive_io(ap)
            try
                write(io, text)
            finally
                close(io)
            end
            return last_rel
        catch err
            err isa InterruptException && rethrow()
            _run_log_errno_taken(err) && continue
            throw(ConfigError("run log: failed to write $last_rel: $(format_error(err))"))
        end
    end
    throw(ConfigError("run log: too many files named like $stem (refusing to overwrite)"))
end

function write_run_log_for_check_result!(
        root::AbstractString,
        policy::PolicyBundle,
        result::CheckResult,
        argv::Vector{String},
        started_at::RunLogInstant;
        diff_base = nothing,
    )
    run_log_enabled(policy) || return nothing
    collected = collect_run_log_metadata(root, argv, started_at; diff_base = diff_base)
    return write_run_log_file!(
        root,
        policy,
        result,
        collected.meta,
        started_at,
        collected.head_short,
    )
end

function write_run_log_for_early_exit!(
        root::AbstractString,
        policy::PolicyBundle,
        exit_code::Int,
        err;
        argv::Vector{String},
        started_at::RunLogInstant,
        diff_base = nothing,
        config_source::ConfigSource = ConfigSource(),
    )
    run_log_enabled(policy) || return nothing
    error_class = _error_class_name(err)
    collected = collect_run_log_metadata(
        root,
        argv,
        started_at;
        diff_base = diff_base,
        error_class = error_class,
    )
    result = _minimal_run_log_result(exit_code; complete = false, config_source = config_source)
    return write_run_log_file!(
        root,
        policy,
        result,
        collected.meta,
        started_at,
        collected.head_short,
    )
end

function rethrow_preserving_with_run_log_failure(primary, log_err)
    suffix = "run log write failed: $(format_error(log_err))"
    if primary isa ConfigError
        throw(ConfigError(primary.msg * "; " * suffix))
    elseif primary isa GitError
        throw(GitError(primary.msg * "; " * suffix))
    elseif primary isa SourceError
        throw(SourceError(primary.msg * "; " * suffix))
    elseif primary isa ArgumentError
        throw(ArgumentError(primary.msg * "; " * suffix))
    elseif primary isa InternalError
        throw(InternalError(primary.msg * "; " * suffix, primary.bt))
    else
        rethrow(primary)
    end
end
