using Test

include(joinpath(@__DIR__, "git_test_helpers.jl"))

const _CI_WORKFLOW = joinpath(ROOT, ".github", "workflows", "CI.yml")
const _CI_DOGFOOD_STEP_MARKER = "Run dogfood script from base ref (not PR tree)"

function _extract_ci_dogfood_step_run(repo_root::AbstractString)
    repo_root = abspath(String(repo_root))
    path = joinpath(repo_root, ".github", "workflows", "CI.yml")
    lines = readlines(path)
    start_i = findfirst(l -> occursin(_CI_DOGFOOD_STEP_MARKER, l), lines)
    start_i === nothing && error("CI dogfood step not found in $(path)")
    run_i = nothing
    for i in (start_i + 1):length(lines)
        if occursin(r"^\s+run:\s*\|\s*$", lines[i])
            run_i = i
            break
        end
    end
    run_i === nothing && error("CI dogfood step run block not found in $(path)")
    body = String[]
    for i in (run_i + 1):length(lines)
        line = lines[i]
        if occursin(r"^      - ", line)
            break
        end
        push!(body, line)
    end
    isempty(body) && error("CI dogfood run block empty in $(path)")
    indents = Int[]
    for l in body
        isempty(strip(l)) && continue
        push!(indents, length(l) - length(lstrip(l)))
    end
    indent = isempty(indents) ? 0 : minimum(indents)
    content = [l[(indent + 1):end] for l in body]
    while !isempty(content) && isempty(strip(content[end]))
        pop!(content)
    end
    return join(content, '\n')
end

function _ci_dogfood_run_block_for_prove(script::AbstractString)
    out = String[]
    for line in split(String(script), '\n')
        if startswith(strip(line), "exec ") && occursin("CI_DOGFOOD_RUN_SCRIPT", line)
            push!(out, ": # hermetic: skip dogfood exec")
            continue
        end
        push!(out, line)
    end
    return join(out, '\n')
end

function _file_sha256(path::AbstractString)
    out = read(`shasum -a 256 $path`, String)
    return strip(split(out)[1])
end

function _run_ci_dogfood_step_script(
        script::AbstractString,
        repo::AbstractString,
        runner_temp::AbstractString;
        extra_env = Pair{String, Union{String, Nothing}}[],
    )
    script_path = joinpath(runner_temp, "ci-dogfood-step.sh")
    write(script_path, script)
    chmod(script_path, 0o755)
    cmd = `bash $(abspath(script_path))`
    env = copy(ENV)
    env["GITHUB_WORKSPACE"] = abspath(String(repo))
    env["RUNNER_TEMP"] = abspath(String(runner_temp))
    env["GITHUB_BASE_REF"] = "main"
    env["DOGFOOD_DIR"] = joinpath(runner_temp, "dogfood-out")
    mkdir(env["DOGFOOD_DIR"])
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
    err_s = String(take!(stderr))
    parsed = Dict{String, String}()
    for line in split(err_s, '\n')
        startswith(line, "ci_dogfood_from_base: ") || continue
        kv = strip(line[length("ci_dogfood_from_base: "):end])
        eq = findfirst('=', kv)
        eq === nothing && continue
        parsed[kv[1:(eq - 1)]] = kv[(eq + 1):end]
    end
    return proc, err_s, parsed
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
    prove_block = _ci_dogfood_run_block_for_prove(_extract_ci_dogfood_step_run(ROOT))

    @testset "dogfood job does not execute workspace verdict scripts" begin
        block = _extract_ci_dogfood_step_run(ROOT)
        @test !occursin("test/support", block)
        @test !occursin("./scripts/dogfood.sh", block)
        @test !occursin("bash test/", block)
    end

    @testset "PR-side edit does not change extracted script bytes" begin
        repo, base_sha = _ci_pr_repo_with_divergent_dogfood()
        runner_temp = mktempdir()
        try
            @test occursin("PR_HEAD", read(joinpath(repo, "scripts", "dogfood.sh"), String))
            proc, _err_s, parsed = _run_ci_dogfood_step_script(prove_block, repo, runner_temp)
            @test proc.exitcode == 0
            run_script = get(parsed, "runner_script", "")
            digest = get(parsed, "script_sha256", "")
            @test get(parsed, "base_sha", "") == base_sha
            @test !isempty(digest)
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
            proc, _, _ = _run_ci_dogfood_step_script(
                prove_block,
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
            proc, err_s, _ = _run_ci_dogfood_step_script(prove_block, dir, runner_temp)
            @test proc.exitcode != 0
            @test occursin("has no scripts/dogfood.sh", err_s)
        finally
            rm(dir; force = true, recursive = true)
            rm(runner_temp; force = true, recursive = true)
        end
    end
end
