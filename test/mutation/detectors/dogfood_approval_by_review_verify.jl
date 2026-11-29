# Verify dogfood forwards --approval-by-review to every check when DOGFOOD_APPROVAL_BY_REVIEW=1.
# 0 = not detected (both human and json invocations carry the flag)
# 42 = detected (mutation dropped flag from at least one check)
using AgentRuleLint
include(joinpath(@__DIR__, "..", "..", "git_test_helpers.jl"))

const _DETECT = 42
const _BASE_REF = "base-tip"

function _write_fake_julia!(path::AbstractString)
    open(path, "w") do io
        write(
            io,
            raw"""#!/usr/bin/env bash
            set -euo pipefail
            if [[ -n "${DOGFOOD_STUB_ASSERT_LOG:-}" ]]; then
              printf '%s\n' "$*" >> "${DOGFOOD_STUB_ASSERT_LOG}"
            fi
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
            fmt=""
            out_arg=""
            while (($#)); do
              case "$1" in
                --format) fmt="$2"; shift 2 ;;
                --output) out_arg="$2"; shift 2 ;;
                *) shift ;;
              esac
            done
            if [[ "${fmt}" == "json" ]]; then
              [[ -n "${out_arg}" ]] || { echo "missing --output" >&2; exit 125; }
              printf '' > "${out_arg}"
              exit 0
            fi
            printf 'stub-ok\n'
            exit 0
            """,
        )
    end
    chmod(path, 0o755)
    return path
end

function _repo_with_dogfood(dogfood_src::AbstractString)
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
    repo = _repo_with_dogfood(dogfood_src)
    bindir = mktempdir()
    out = mktempdir()
    assert_log = joinpath(out, "assert.log")
    try
        _write_fake_julia!(joinpath(bindir, "julia"))
        script = joinpath(repo, "scripts", "dogfood.sh")
        env = copy(ENV)
        env["PATH"] = "$(bindir):$(get(ENV, "PATH", ""))"
        env["DOGFOOD_STUB_ASSERT_LOG"] = assert_log
        env["DOGFOOD_APPROVAL_BY_REVIEW"] = "1"
        delete!(env, "HOME")
        delete!(env, "GIT_CONFIG_GLOBAL")
        delete!(env, "GIT_CONFIG_NOSYSTEM")
        cmd = setenv(
            `bash $script $_BASE_REF $out human,json`,
            env;
            dir = repo,
        )
        proc = run(ignorestatus(cmd))
        proc.termsignal != 0 && return 128 + proc.termsignal
        proc.exitcode != 0 && return proc.exitcode
        log = isfile(assert_log) ? read(assert_log, String) : ""
        n = count("--approval-by-review", log)
        return n < 2 ? _DETECT : 0
    finally
        rm(repo; force = true, recursive = true)
        rm(bindir; force = true, recursive = true)
        rm(out; force = true, recursive = true)
    end
end

root = normpath(joinpath(@__DIR__, "..", "..", ".."))
dogfood = joinpath(root, "scripts", "dogfood.sh")
isfile(dogfood) || error("missing $dogfood")
exit(main(dogfood))
