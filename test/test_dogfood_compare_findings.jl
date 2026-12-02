using Test

const _COMPARE = joinpath(ROOT, "scripts", "dogfood_compare_findings.jl")

function _julia_compare_cmd(base::AbstractString, head::AbstractString)
    env = copy(ENV)
    env["JULIA_LOAD_PATH"] = "@:@stdlib"
    julia = Base.julia_cmd()
    return setenv(
        `$julia --startup-file=no --project=$(ROOT) $(_COMPARE) $base $head`,
        env;
        dir = ROOT,
    )
end

function _write_jsonl(
        path::AbstractString,
        diags::Vector{<:AbstractDict};
        exit_code::Int = 0,
    )
    return open(path, "w") do io
        println(io, """{"type":"header"}""")
        for d in diags
            println(io, JSON.json(d))
        end
        println(io, JSON.json(Dict("type" => "summary", "complete" => true, "exit_code" => exit_code)))
    end
end

function _run_compare(base::AbstractString, head::AbstractString)
    stdout = IOBuffer()
    stderr = IOBuffer()
    proc = run(
        ignorestatus(pipeline(_julia_compare_cmd(base, head); stdout, stderr));
        wait = true,
    )
    return proc, String(take!(stdout)), String(take!(stderr))
end

function _diag(;
        rule_id::AbstractString,
        path::AbstractString,
        fingerprint::AbstractString,
        message::AbstractString = "msg",
        anchor_line::Int = 2,
        disposition::AbstractString = "must-fix",
    )
    return Dict(
        "type" => "diagnostic",
        "rule_id" => rule_id,
        "path" => path,
        "anchor_line" => anchor_line,
        "fingerprint" => fingerprint,
        "disposition" => disposition,
        "suppressed" => false,
        "message" => message,
    )
end

@testset "dogfood_compare_findings.jl" begin
    dir = mktempdir()
    try
        base = joinpath(dir, "base.jsonl")
        head = joinpath(dir, "head.jsonl")
        shared = Dict(
            "type" => "diagnostic",
            "rule_id" => "silent-catch",
            "path" => "src/a.jl",
            "anchor_line" => 2,
            "fingerprint" => "fp1",
            "disposition" => "must-fix",
            "suppressed" => false,
            "message" => "msg",
        )
        _write_jsonl(base, [shared])
        _write_jsonl(head, [shared])
        proc, out, _ = _run_compare(base, head)
        @test proc.exitcode == 0
        @test occursin("finding sets match", out)

        @testset "both sides have no active findings (#336)" begin
            _write_jsonl(base, Dict{String, Any}[])
            _write_jsonl(head, Dict{String, Any}[])
            proc, out, _ = _run_compare(base, head)
            @test proc.exitcode == 0
            @test occursin("finding sets match", out)
            @test occursin("(0 finding(s))", out)
        end

        @testset "empty base, finding on head only" begin
            _write_jsonl(base, Dict{String, Any}[])
            _write_jsonl(head, [shared])
            proc, out, _ = _run_compare(base, head)
            @test proc.exitcode == 0
            @test occursin("finding sets differ", out)
            @test occursin("only in head linter", out)
            @test occursin("only-head:", out)
        end

        @testset "finding on base only, empty head" begin
            _write_jsonl(base, [shared])
            _write_jsonl(head, Dict{String, Any}[])
            proc, out, _ = _run_compare(base, head)
            @test proc.exitcode == 0
            @test occursin("finding sets differ", out)
            @test occursin("only in base linter", out)
            @test occursin("only-base:", out)
        end

        @testset "malformed jsonl fails closed" begin
            bad = joinpath(dir, "bad.jsonl")
            write(bad, "not json\n")
            proc, _, err = _run_compare(bad, head)
            @test proc.exitcode == 1
            @test occursin("dogfood_compare:", err)
            @test occursin("invalid JSON", err)

            trunc = joinpath(dir, "trunc.jsonl")
            write(trunc, """{"type":"header"}\nnot json at all\n""")
            proc, _, err = _run_compare(trunc, head)
            @test proc.exitcode == 1
            @test occursin("dogfood_compare:", err)
            @test occursin("invalid JSON", err)

            proc, _, err = _run_compare(joinpath(dir, "missing.jsonl"), head)
            @test proc.exitcode == 1
            @test occursin("cannot read", err)
        end

        only = _diag(
            rule_id = "protected-paths",
            path = ".github/workflows/CI.yml",
            fingerprint = "fp2",
            anchor_line = 1,
            disposition = "needs-human-approval",
            message = "protected",
        )
        _write_jsonl(head, [shared, only])
        proc, out, _ = _run_compare(base, head)
        @test proc.exitcode == 0
        @test occursin("finding sets differ", out)
        @test occursin("only in head linter", out)
        @test occursin("only-head:", out)

        summary = joinpath(dir, "summary.md")
        env_summary = copy(ENV)
        env_summary["JULIA_LOAD_PATH"] = "@:@stdlib"
        env_summary["GITHUB_STEP_SUMMARY"] = summary
        julia = Base.julia_cmd()
        proc = run(
            ignorestatus(
                setenv(
                    `$julia --startup-file=no --project=$(ROOT) $(_COMPARE) $base $head`,
                    env_summary;
                    dir = ROOT,
                ),
            );
            wait = true,
        )
        @test proc.exitcode == 0
        @test isfile(summary)
        sum_text = read(summary, String)
        @test occursin("Only in head linter", sum_text)
        @test occursin("CI.yml", sum_text)
    finally
        rm(dir; force = true, recursive = true)
    end
end
