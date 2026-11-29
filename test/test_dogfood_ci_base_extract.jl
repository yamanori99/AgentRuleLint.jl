using Test

include(joinpath(@__DIR__, "git_test_helpers.jl"))

const _CI_DOGFOOD_HELPER = joinpath(@__DIR__, "support", "ci_dogfood_from_base.sh")

function _file_sha256(path::AbstractString)
    out = read(`shasum -a 256 $path`, String)
    return strip(split(out)[1])
end

function _run_ci_dogfood_prove(
        repo::AbstractString,
        runner_temp::AbstractString;
        base_ref::AbstractString = "main",
        extra_env = Pair{String, Union{String, Nothing}}[],
    )
    repo = abspath(String(repo))
    cmd = `bash $(abspath(_CI_DOGFOOD_HELPER)) prove`
    env = copy(ENV)
    env["GITHUB_WORKSPACE"] = repo
    env["GITHUB_BASE_REF"] = String(base_ref)
    env["CI_DOGFOOD_RUNNER_TEMP"] = abspath(String(runner_temp))
    delete!(env, "RUNNER_TEMP")
    env["PATH"] = get(ENV, "PATH", "")
    for (k, v) in extra_env
        if v === nothing
            delete!(env, k)
        else
            env[k] = String(v)
        end
    end
    stdout = IOBuffer()
    stderr = IOBuffer()
    proc = run(ignorestatus(pipeline(setenv(cmd, env); stdout, stderr)), wait = true)
    out_s = strip(String(take!(stdout)))
    err_s = String(take!(stderr))
    out_lines = filter(!isempty, split(out_s, '\n'))
    parsed = Dict{String, String}()
    for line in split(err_s, '\n')
        startswith(line, "ci_dogfood_from_base: ") || continue
        kv = strip(line[length("ci_dogfood_from_base: "):end])
        eq = findfirst('=', kv)
        eq === nothing && continue
        parsed[kv[1:(eq - 1)]] = kv[(eq + 1):end]
    end
    return proc, out_lines, err_s, parsed
end

function _ci_pr_repo_with_divergent_dogfood()
    dir = mktempdir()
    init_git_repo!(dir)
    mkpath(joinpath(dir, "scripts"))
    write(
        joinpath(dir, "scripts", "dogfood.sh"),
        "#!/usr/bin/env bash\nset -euo pipefail\necho CI_DOGFOOD_SCRIPT_MARKER=BASE\n",
    )
    chmod(joinpath(dir, "scripts", "dogfood.sh"), 0o755)
    write(joinpath(dir, "README.md"), "base\n")
    git_commit_all!(dir, "base")
    base_sha = strip(git_read(dir, "rev-parse", "HEAD"))
    run_git_cmd(dir, "update-ref", "refs/remotes/origin/main", base_sha; cwd = dir)
    write(
        joinpath(dir, "scripts", "dogfood.sh"),
        "#!/usr/bin/env bash\nset -euo pipefail\necho CI_DOGFOOD_SCRIPT_MARKER=PR_HEAD\n",
    )
    git_commit_all!(dir, "pr-head")
    return dir, base_sha
end

@testset "ci dogfood base script extraction" begin
    @testset "PR-side edit does not change extracted script bytes" begin
        repo, base_sha = _ci_pr_repo_with_divergent_dogfood()
        runner_temp = mktempdir()
        try
            base_script_path = joinpath(repo, "scripts", "dogfood.sh")
            @test occursin("PR_HEAD", read(base_script_path, String))

            proc, out_lines, err_s, parsed = _run_ci_dogfood_prove(repo, runner_temp)
            @test proc.exitcode == 0
            @test length(out_lines) == 2
            run_script, digest = out_lines[1], out_lines[2]

            @test get(parsed, "base_sha", "") == base_sha
            @test get(parsed, "script_sha256", "") == digest
            @test get(parsed, "runner_script", "") == run_script
            @test !startswith(abspath(run_script), abspath(repo) * "/")
            @test isfile(run_script)
            @test occursin("CI_DOGFOOD_SCRIPT_MARKER=BASE", read(run_script, String))
            @test digest == _file_sha256(run_script)
            extracted = get(parsed, "extracted_path", "")
            @test !isempty(extracted)
            @test isfile(extracted)
            @test read(extracted, String) == read(run_script, String)
        finally
            rm(repo; force = true, recursive = true)
            rm(runner_temp; force = true, recursive = true)
        end
    end

    @testset "fail closed when GITHUB_BASE_REF unset" begin
        repo = mktempdir()
        runner_temp = mktempdir()
        try
            proc, _, _, _ = _run_ci_dogfood_prove(
                repo,
                runner_temp;
                extra_env = ["GITHUB_BASE_REF" => nothing],
            )
            @test proc.exitcode != 0
        finally
            rm(repo; force = true, recursive = true)
            rm(runner_temp; force = true, recursive = true)
        end
    end

    @testset "fail closed when base ref lacks scripts/dogfood.sh" begin
        dir = mktempdir()
        runner_temp = mktempdir()
        try
            init_git_repo!(dir)
            write(joinpath(dir, "README.md"), "no script\n")
            git_commit_all!(dir, "base")
            base_sha = strip(git_read(dir, "rev-parse", "HEAD"))
            run_git_cmd(dir, "update-ref", "refs/remotes/origin/main", base_sha; cwd = dir)
            proc, _, err_s, _ = _run_ci_dogfood_prove(dir, runner_temp)
            @test proc.exitcode != 0
            @test occursin("has no scripts/dogfood.sh", err_s)
        finally
            rm(dir; force = true, recursive = true)
            rm(runner_temp; force = true, recursive = true)
        end
    end
end
