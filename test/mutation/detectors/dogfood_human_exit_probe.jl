# Detector helper for dogfood human exit propagation (not a standalone mutation harness).

using AgentRuleLint

const _DETECTED_EXIT = 42

include(joinpath(@__DIR__, "..", "..", "git_test_helpers.jl"))

function _fake_julia_body()::String
    return raw"""#!/usr/bin/env bash
set -euo pipefail
if [[ "$*" == *"Pkg.instantiate"* ]] || [[ "$*" == *"Pkg.precompile"* ]]; then
  exit 0
fi
if [[ "$*" == *"--version"* ]]; then
  echo "julia version 1.13.4"
  exit 0
fi
fmt=""
diff_arg=""
cfg_arg=""
while (($#)); do
  case "$1" in
    --format) fmt="$2"; shift 2 ;;
    --diff) diff_arg="$2"; shift 2 ;;
    --config-from) cfg_arg="$2"; shift 2 ;;
    *) shift ;;
  esac
done
if [[ "${fmt}" == "human" ]]; then
  echo ok
  exit "${STUB_HUMAN_EXIT:-1}"
fi
if [[ "${fmt}" == "json" ]]; then
  exit 0
fi
exit 0
"""
end

function _two_commit_repo!(dogfood_path::AbstractString)
    dir = mktempdir()
    init_git_repo!(dir)
    mkpath(joinpath(dir, "scripts"))
    cp(dogfood_path, joinpath(dir, "scripts", "dogfood.sh"); force = true)
    chmod(joinpath(dir, "scripts", "dogfood.sh"), 0o755)
    write(joinpath(dir, "Project.toml"), "name = \"StubPkg\"\nversion = \"0.0.1\"\n")
    write(joinpath(dir, "src.jl"), "v = 1\n")
    git_commit_all!(dir, "base")
    AgentRuleLint.run_git_cmd(dir, "branch", "base-tip", "HEAD"; cwd = dir)
    write(joinpath(dir, "src.jl"), "v = 2\n")
    git_commit_all!(dir, "head")
    return dir
end

function main()
    root = normpath(joinpath(@__DIR__, "..", "..", ".."))
    dogfood = joinpath(root, "scripts", "dogfood.sh")
    isfile(dogfood) || error("missing scripts/dogfood.sh under $root")

    repo = _two_commit_repo!(dogfood)
    bindir = mktempdir()
    try
        julia = joinpath(bindir, "julia")
        write(julia, _fake_julia_body())
        chmod(julia, 0o755)

        out = mktempdir()
        script = joinpath(repo, "scripts", "dogfood.sh")
        cmd = `bash $script base-tip $out human,json`
        env = Dict{String, String}()
        for (k, v) in ENV
            env[k] = v
        end
        delete!(env, "HOME")
        delete!(env, "GIT_CONFIG_GLOBAL")
        delete!(env, "GIT_CONFIG_NOSYSTEM")
        env["PATH"] = "$(bindir):$(get(ENV, "PATH", ""))"
        env["STUB_HUMAN_EXIT"] = "1"

        proc = run(ignorestatus(setenv(cmd; dir = repo, env)))
        code = proc.exitcode
        if code == 1
            exit(0)
        elseif code == 0
            exit(_DETECTED_EXIT)
        else
            exit(3)
        end
    finally
        rm(repo; force = true, recursive = true)
        rm(bindir; force = true, recursive = true)
    end
end

main()