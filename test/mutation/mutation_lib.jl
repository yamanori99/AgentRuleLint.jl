# Standalone mutation harness (not run from Pkg.test):
# snapshot the repo to a temp clone, patch the copy only, never write real `src/`.

const MUTATION_ROOT = normpath(joinpath(@__DIR__, "..", ".."))
const _MUTATION_SNAPSHOT_DIR = "repo"

"""Child exit when a verify script signals mutation detected (distinct from Julia's default `1` on crash)."""
const _MUTATION_VERIFY_DETECTED_EXIT = 42  # same contract as `_MUTATION_HITS_EXIT` in mutation_subprocess_helpers.jl

"""Mutation applied but fail-closed / detector check still green (survived)."""
struct MutationSurvived <: Exception
    msg::String
end

"""Verify subprocess exited with a code other than 0 or `_MUTATION_VERIFY_DETECTED_EXIT`."""
struct MutationVerifyCrashed <: Exception
    msg::String
end

Base.showerror(io::IO, e::MutationSurvived) = print(io, e.msg)
Base.showerror(io::IO, e::MutationVerifyCrashed) = print(io, e.msg)

"""
Run a detector helper with a strict exit contract:

- 0 → finding still present (detector alive) → return false
- 2 → finding absent (detector disabled) → return true
- anything else (including Julia's usual 1 on uncaught errors) → harness failure

Do not use exit 1 for "disabled": that collides with ProcessExited(1) from crashes.
"""
function _require_no_signal(proc, ctx::AbstractString)
    sig = proc.termsignal
    sig == 0 && return nothing
    error("$ctx: subprocess terminated by signal $sig")
end

function detector_disabled(cmd::Cmd; dir::AbstractString = MUTATION_ROOT)
    proc = run(ignorestatus(setenv(cmd; dir = dir)))
    _require_no_signal(proc, "detector helper")
    code = proc.exitcode
    code == 2 && return true
    code == 0 && return false
    error("detector helper crashed with exit $code (expected 0=alive or 2=disabled): $cmd")
end

function assert_detector_alive(cmd::Cmd; dir::AbstractString = MUTATION_ROOT)
    proc = run(ignorestatus(setenv(cmd; dir = dir)))
    _require_no_signal(proc, "detector helper")
    proc.exitcode == 0 ||
        error("detector not alive (expected exit 0, got $(proc.exitcode)): $cmd")
    return true
end

const _MUTATION_SNAPSHOT_PATHS = ("src", "test")

function _mutation_snapshot_git_status!(root::AbstractString = MUTATION_ROOT)
    return read(
        `git -C $(root) status --porcelain -- src test`,
        String,
    )
end

function _mutation_snapshot_worktree_porcelain(root::AbstractString = MUTATION_ROOT)
    return _mutation_snapshot_git_status!(root)
end

"""Refuse when `git clone` would omit uncommitted work under `src/` or `test/`."""
function assert_mutation_snapshot_worktree_clean!(ctx::AbstractString; root::AbstractString = MUTATION_ROOT)
    status = strip(_mutation_snapshot_worktree_porcelain(root))
    isempty(status) ||
        error(
        "$ctx: working tree under src/ or test/ is not committed; " *
            "git clone snapshot would omit these changes:\n$status",
    )
    return nothing
end

function assert_real_src_clean(root::AbstractString = MUTATION_ROOT)
    status = read(`git -C $(root) status --porcelain -- src`, String)
    isempty(strip(status)) || error("real src/ is dirty after mutation harness:\n$status")
    return nothing
end

"""
Run a verify subprocess with a strict exit contract:

- `0` → mutation not detected (protection still holds) → return `false`
- `_MUTATION_VERIFY_DETECTED_EXIT` (42) → mutation detected → return `true`
- any other code (including Julia's default `1` on parse/load/uncaught errors) → harness crash
"""
function mutation_verify_detected(cmd::Cmd; dir::AbstractString)
    proc = run(ignorestatus(setenv(cmd; dir = dir)))
    sig = proc.termsignal
    code = proc.exitcode
    if sig != 0
        throw(
            MutationVerifyCrashed(
                "verify subprocess terminated by signal $sig (exit $code): $cmd",
            ),
        )
    end
    code == 0 && return false
    code == _MUTATION_VERIFY_DETECTED_EXIT && return true
    throw(
        MutationVerifyCrashed(
            "verify subprocess crashed with exit $code " *
                "(expected 0=not detected or $(_MUTATION_VERIFY_DETECTED_EXIT)=detected): $cmd",
        ),
    )
end

function mutation_verify_script(project::AbstractString, script::AbstractString; dir::AbstractString)
    cmd = _julia_project_cmd(project, "-e", script)
    return mutation_verify_detected(cmd; dir = dir)
end

function mutation_verify_driver(project::AbstractString, rel_script::AbstractString; dir::AbstractString)
    cmd = _julia_project_cmd(project, rel_script)
    return mutation_verify_detected(cmd; dir = dir)
end

function _mutation_git_clone!(dest::AbstractString)
    parent = dirname(dest)
    mkpath(parent)
    proc = run(
        ignorestatus(
            `git clone -q --no-hardlinks --local $(MUTATION_ROOT) $(dest)`,
        ),
    )
    proc.exitcode == 0 ||
        error("mutation repo snapshot failed: git clone exit $(proc.exitcode)")
    isdir(dest) || error("mutation repo snapshot missing: $dest")
    return dest
end

"""Return `(parent_dir, repo_root)` for an isolated working-tree clone of `MUTATION_ROOT`."""
function _mutation_temp_repo()
    parent = mktempdir()
    dest = joinpath(parent, _MUTATION_SNAPSHOT_DIR)
    try
        _mutation_git_clone!(dest)
        return parent, dest
    catch err
        rm(parent; recursive = true, force = true)
        rethrow(err)
    end
end

function _mutation_refresh_repo!(repo_root::AbstractString)
    parent = dirname(repo_root)
    rm(repo_root; recursive = true, force = true)
    _mutation_git_clone!(joinpath(parent, _MUTATION_SNAPSHOT_DIR))
    return nothing
end

function _julia_project_cmd(project::AbstractString, args::AbstractString...)
    # Same interpreter as this process; avoid bare `julia` on PATH.
    # existing: reuse pkgimages where valid (fast spawn). Fail-closed if stale: an image
    # from before the temp-copy patch loads unmutated src, mutated verify gets "not detected",
    # and run_source_mutation throws MutationSurvived — not a false PASS.
    return Cmd(
        [
            Base.julia_cmd().exec...,
            "--compiled-modules=existing",
            "--startup-file=no",
            "--project=$(project)",
            args...,
        ],
    )
end

function run_source_mutation(;
        name::String,
        rel_path::AbstractString,
        needle::AbstractString,
        replacement::AbstractString,
        verify::Function,
        replace_count::Integer = 1,
        extra_patches::Vector{Pair{String, String}} = Pair{String, String}[],
    )
    try
        assert_mutation_snapshot_worktree_clean!(name)
        real_path = joinpath(MUTATION_ROOT, String(rel_path))
        isfile(real_path) || error("$name: missing source $rel_path")
        orig = read(real_path, String)
        occursin(needle, orig) || error("$name: mutation needle missing in $rel_path")
        # Default replace_count=1 keeps single-site mutations precise; pass a
        # larger value (or typemax(Int)) when every matching call site must be
        # patched (e.g. both explain resolve_policy sites after #83).
        patched = replace(orig, needle => replacement; count = Int(replace_count))
        patched == orig && error("$name: replacement left source unchanged")
        if replace_count > 1
            n = count(replacement, patched)
            n < 2 && error("$name: expected ≥2 replacement sites, found $n")
        end
        for (extra_needle, extra_replacement) in extra_patches
            occursin(extra_needle, patched) ||
                error("$name: extra patch needle missing in $rel_path")
            next = replace(patched, extra_needle => extra_replacement; count = Int(replace_count))
            next == patched && error("$name: extra patch left source unchanged")
            patched = next
        end

        parent, tmp = _mutation_temp_repo()
        try
            path = joinpath(tmp, String(rel_path))
            isfile(path) || error("$name: missing source in temp copy $rel_path")
            if verify(tmp)
                error("$name: verify is vacuous (reports mutation detected on unmutated copy)")
            end
            println("  control: not detected")
            # Verify may touch the temp tree (probes, configs); reset before mutating.
            _mutation_refresh_repo!(tmp)
            path = joinpath(tmp, String(rel_path))
            isfile(path) || error("$name: missing source in temp copy $rel_path")
            write(path, patched)
            cmp_proc = run(ignorestatus(`cmp -s $real_path $path`))
            _require_no_signal(cmp_proc, "$name: cmp")
            cmp_proc.exitcode == 0 && error("$name: cmp shows temp copy unchanged after mutation")
            load_cmd = _julia_project_cmd(tmp, "-e", "using AgentRuleLint")
            load_proc = run(ignorestatus(setenv(load_cmd; dir = tmp)))
            _require_no_signal(load_proc, "$name: using AgentRuleLint")
            load_proc.exitcode != 0 && error("$name: using AgentRuleLint failed after mutation")
            if !verify(tmp)
                throw(MutationSurvived("$name: fail-closed check still passed after mutation"))
            end
            println("  mutated: detected")
            println("PASS: ", name)
        finally
            rm(parent; recursive = true, force = true)
        end
        assert_real_src_clean()
        return nothing
    catch err
        if err isa MutationSurvived
            println(stderr, err.msg)
            exit(1)
        end
        showerror(stderr, err)
        println(stderr)
        exit(3)
    end
end
