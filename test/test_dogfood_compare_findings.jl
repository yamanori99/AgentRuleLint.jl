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

function _write_jsonl(path::AbstractString, diags::Vector{<:AbstractDict})
    return open(path, "w") do io
        println(io, """{"type":"header"}""")
        for d in diags
            println(io, JSON.json(d))
        end
        println(io, """{"type":"summary","complete":true,"exit_code":0}""")
    end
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
        stdout = IOBuffer()
        proc = run(
            ignorestatus(pipeline(_julia_compare_cmd(base, head); stdout)),
            wait = true,
        )
        @test proc.exitcode == 0
        out = String(take!(stdout))
        @test occursin("finding sets match", out)

        only = Dict(
            "type" => "diagnostic",
            "rule_id" => "protected-paths",
            "path" => ".github/workflows/CI.yml",
            "anchor_line" => 1,
            "fingerprint" => "fp2",
            "disposition" => "needs-human-approval",
            "suppressed" => false,
            "message" => "protected",
        )
        _write_jsonl(head, [shared, only])
        stdout = IOBuffer()
        proc = run(
            ignorestatus(pipeline(_julia_compare_cmd(base, head); stdout)),
            wait = true,
        )
        @test proc.exitcode == 0
        out = String(take!(stdout))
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
