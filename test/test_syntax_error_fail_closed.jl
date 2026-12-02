@testset "syntax error file fail-closed" begin
    dir = mktempdir()
    bad = joinpath(dir, "syntax_error_tmp.jl")
    try
        write(bad, "x = (\n")
        @test_throws AgentRuleLint.SourceError AgentRuleLint.check(dir; paths = ["syntax_error_tmp.jl"])
    finally
        rm(dir, recursive = true, force = true)
    end

    @testset "corpus conflict markers throw SourceError (#349)" begin
        fixture = joinpath(@__DIR__, "corpus", "conflict_markers.jl.parsefail")
        dir = mktempdir()
        try
            rel = "conflict_markers.jl"
            write(joinpath(dir, rel), read(fixture, String))
            @test_throws AgentRuleLint.SourceError AgentRuleLint.check(dir; paths = [rel])
        finally
            rm(dir, recursive = true, force = true)
        end
    end
end
