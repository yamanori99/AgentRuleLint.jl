# Issue #217: expect markers must match JuliaSyntax comment trivia only.

const _MARKER = "# " * "agentrulelint-expect: silent-catch"

function ea_hits(root::AbstractString, rel::AbstractString)
    res = AgentRuleLint.check(root; paths = [rel])
    return filter(d -> d.rule_id == "expect-audit" && d.path == rel, res.violations)
end

@testset "expect marker in strings is ignored (#217)" begin
    @testset "not reported: marker inside literals" begin
        cases = [
            ("one_line_string.jl", "s = \"$_MARKER reason=\\\"x\\\"\"\n"),
            ("write_arg.jl", "write(\"f\", \"$_MARKER reason=\\\"x\\\"\\n\")\n"),
            ("triple_string.jl", "s = \"\"\"\n$_MARKER reason=\"x\"\n\"\"\"\n"),
            ("raw_string.jl", "s = raw\"$_MARKER reason=\\\"x\\\"\"\n"),
            ("interp_string.jl", "x = 1\ns = \"a \$x $_MARKER reason=\\\"x\\\"\"\n"),
            ("cmd_literal.jl", "x = `\n$_MARKER reason=\"x\"\n`\n"),
            ("doc_string.jl", "\"\"\"\n$_MARKER reason=\"x\"\n\"\"\"\n"),
        ]
        root = mktempdir()
        try
            for (rel, src) in cases
                write(joinpath(root, rel), src)
                @test isempty(ea_hits(root, rel))
            end
        finally
            rm(root; recursive = true, force = true)
        end
    end

    @testset "still reported: real line comment" begin
        root = mktempdir()
        rel = "real_comment.jl"
        try
            write(
                joinpath(root, rel),
                "$_MARKER reason=\"must anchor to try or catch\"\nx = 1\n",
            )
            hits = ea_hits(root, rel)
            @test length(hits) == 1
            @test only(hits).message == "expect not anchored to rule target syntax"
        finally
            rm(root; recursive = true, force = true)
        end
    end

    @testset "still reported: block comment expect forbidden" begin
        root = mktempdir()
        rel = "block.jl"
        block = "#= " * "agentrulelint" * "-expect: expect-audit reason=\"nope\" =#\n"
        try
            write(joinpath(root, rel), block)
            hits = ea_hits(root, rel)
            @test length(hits) == 1
            @test only(hits).message == "block comment expect forbidden"
        finally
            rm(root; recursive = true, force = true)
        end
    end

    @testset "parse failure uses conservative text scan" begin
        root = mktempdir()
        rel = "parse_fail.jl"
        try
            write(joinpath(root, rel), "$_MARKER reason=\"ok\"\ntry\nx=1\n")
            res, _ = AgentRuleLint.run_check_pipeline(root; paths = [rel])
            ea = filter(d -> d.rule_id == "expect-audit" && d.path == rel, res.violations)
            @test !isempty(ea)
            @test_throws AgentRuleLint.SourceError AgentRuleLint.check(root; paths = [rel])
        finally
            rm(root; recursive = true, force = true)
        end
    end
end