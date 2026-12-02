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
        # Corpus shape from NEWS.md (#340); kept inline so whitespace-gate never tracks marker lines.
        fixture = """
        <<<<<<< HEAD
        x = 1
        =======
        y = 2
        >>>>>>> branch
        """
        dir = mktempdir()
        try
            rel = "conflict_markers.jl"
            write(joinpath(dir, rel), fixture)
            @test_throws AgentRuleLint.SourceError AgentRuleLint.check(dir; paths = [rel])
        finally
            rm(dir, recursive = true, force = true)
        end
    end
end
