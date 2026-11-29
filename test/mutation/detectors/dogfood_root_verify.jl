# Verify dogfood honours DOGFOOD_ROOT for repository root resolution.
# 0 = not detected (meta.root matches DOGFOOD_ROOT)
# 42 = detected (ignored DOGFOOD_ROOT)
using AgentRuleLint
using JSON
include(joinpath(@__DIR__, "..", "..", "git_test_helpers.jl"))

const _DETECT = 42
const _BASE_REF = "base-tip"

function _write_fake_julia!(path::AbstractString)
    open(path, "w") do io
        write(
            io,
            raw"""#!/usr/bin/env bash
            set -euo pipefail
            if [[ "$*" == *"Pkg.instantiate"* ]] || [[ "$*" == *"Pkg.precompile"* ]]; then
              exit 0
            fi
            if [[ "$*" == *"--version"* ]]; then
              echo "julia version 1.13.4"
              exit 0
            fi
            if [[ "$*" != *"AgentRuleLint check"* ]]; then
              exit 125
            fi
            exit 0
            """,
        )
    end
    chmod(path, 0o755)
    return path
end

function _stub_repo(dogfood_src::AbstractString)
    dir = mktempdir()
    init_git_repo!(dir)
    mkpath(joinpath(dir, "scripts"))
    cp(dogfood_src, joinpath(dir, "scripts", "dogfood.sh"))
    chmod(joinpath(dir, "scripts", "dogfood.sh"), 0o755)
    write(joinpath(dir, "Project.toml"), "name = \"StubPkg\"\nversion = \"0.0.1\"\n")
    write(joinpath(dir, "src.jl"), "v = 1\n")
    git_commit_all!(dir, "base")
    AgentRuleLint.run_git_cmd(dir, "branch", _BASE_REF, "HEAD"; cwd = dir)
    write(joinpath(dir, "src.jl"), "v = 2\n")
    git_commit_all!(dir, "head")
    return dir
end

function main(dogfood_src::AbstractString)
    root_repo = _stub_repo(dogfood_src)
    runner_repo = _stub_repo(dogfood_src)
    bindir = mktempdir()
    out = mktempdir()
    try
        _write_fake_julia!(joinpath(bindir, "julia"))
        env = copy(ENV)
        env["PATH"] = "$(bindir):$(get(ENV, "PATH", ""))"
        env["DOGFOOD_ROOT"] = root_repo
        delete!(env, "HOME")
        delete!(env, "GIT_CONFIG_GLOBAL")
        delete!(env, "GIT_CONFIG_NOSYSTEM")
        script = joinpath(runner_repo, "scripts", "dogfood.sh")
        cmd = setenv(`bash $script $_BASE_REF $out human,json`, env; dir = runner_repo)
        proc = run(ignorestatus(cmd))
        proc.termsignal != 0 && return 128 + proc.termsignal
        proc.exitcode != 0 && return proc.exitcode
        meta_path = joinpath(out, "meta.json")
        isfile(meta_path) || return _DETECT
        data = JSON.parse(read(meta_path, String))
        get(data, "root", "") == root_repo || return _DETECT
        return 0
    finally
        rm(root_repo; force = true, recursive = true)
        rm(runner_repo; force = true, recursive = true)
        rm(bindir; force = true, recursive = true)
        rm(out; force = true, recursive = true)
    end
end

root = normpath(joinpath(@__DIR__, "..", "..", ".."))
dogfood = joinpath(root, "scripts", "dogfood.sh")
isfile(dogfood) || error("missing $dogfood")
exit(main(dogfood))
