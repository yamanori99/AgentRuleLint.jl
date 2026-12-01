using Test

const _COMPARE = joinpath(ROOT, "scripts", "dogfood_compare_findings.py")

function _write_jsonl(path::AbstractString, diags::Vector{<:AbstractDict})
    return open(path, "w") do io
        println(io, """{"type":"header"}""")
        for d in diags
            println(io, JSON.json(d))
        end
        println(io, """{"type":"summary","complete":true,"exit_code":0}""")
    end
end

@testset "dogfood_compare_findings.py" begin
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
        out = read(`python3 $(_COMPARE) $base $head`, String)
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
        out = read(`python3 $(_COMPARE) $base $head`, String)
        @test occursin("finding sets differ", out)
        @test occursin("only in head linter", out)
        @test occursin("only-head:", out)
    finally
        rm(dir; force = true, recursive = true)
    end
end
