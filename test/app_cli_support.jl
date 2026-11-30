# Shared helpers for test_app_cli_* (not part of the default ParallelTestRunner suite).

const _APP_ROOT = dirname(@__DIR__)
const _JULIA = joinpath(Sys.BINDIR, Base.julia_exename())
const _PROJECT_TOML = joinpath(_APP_ROOT, "Project.toml")

function _run_capture(cmd::Cmd)
    stdout = IOBuffer()
    stderr = IOBuffer()
    proc = run(ignorestatus(pipeline(cmd; stdout, stderr)), wait = true)
    return proc.exitcode, String(take!(stdout)), String(take!(stderr))
end

# Discard one child run so measured stdout/stderr are not polluted by Julia's
# package precompile progress (see `Base.precompilepkgs` in Julia `precompilation.jl`,
# which writes summary lines such as "Precompiling …" to `io`, defaulting to `stderr`).
function _warmup_capture(cmd::Cmd)
    code, _, _ = _run_capture(cmd)
    return code
end

function _module_cmd(args::Vector{String})
    return Cmd(
        vcat(
            [_JULIA, "--startup-file=no", "--project=$_APP_ROOT", "-m", "AgentRuleLint"],
            args,
        ),
    )
end

# Bundled git (Git.jl) lives under `JULIA_DEPOT_PATH`; offline app develop uses a temp depot.
const _GIT_HEADER_EXECUTABLE_RE = r"git: [^ @\n]+ @"

function _normalize_git_header_executable(s::String)
    out = replace(s, _GIT_HEADER_EXECUTABLE_RE => "git: <GIT> @")
    lines = split(out, '\n'; keepempty = false)
    for (i, ln) in pairs(lines)
        occursin("AgentRuleLint v", ln) || continue
        lines[i] = occursin('…', ln) ? replace(ln, r"pos: utf8.*" => "pos: utf8-line-col, git: <GIT> @ <GIT_VERSION>") : ln
    end
    return join(lines, '\n') * (endswith(out, '\n') ? "\n" : "")
end

function _stage_package_for_apps_develop(root::String)
    staging = mktempdir()
    pkg_dir = joinpath(staging, "AgentRuleLint")
    mkpath(pkg_dir)
    cp(joinpath(root, "Project.toml"), joinpath(pkg_dir, "Project.toml"))
    manifest = joinpath(root, "Manifest.toml")
    isfile(manifest) && cp(manifest, joinpath(pkg_dir, "Manifest.toml"))
    cp(joinpath(root, "src"), joinpath(pkg_dir, "src"))
    return staging, pkg_dir
end

function _seed_depot_for_offline_apps!(dst_depot::String, src_depot::String)
    for sub in ("registries", "clones", "packages")
        src = joinpath(src_depot, sub)
        isdir(src) || continue
        cp(src, joinpath(dst_depot, sub); force = true)
    end
    return nothing
end
