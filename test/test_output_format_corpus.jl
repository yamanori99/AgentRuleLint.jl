@testset "human format corpus" begin
    cd(ROOT) do
        dir = mktempdir()
        out1 = joinpath(dir, "human1.txt")
        out2 = joinpath(dir, "human2.txt")
        try
            @test AgentRuleLint.cli_main(
                ["check", "--format=human", "--output", out1, "test/corpus"],
            ) == 1
            @test AgentRuleLint.cli_main(
                ["check", "--format=human", "--output", out2, "test/corpus"],
            ) == 1
            text1 = read(out1, String)
            text2 = read(out2, String)
            @test !isempty(text1)
            @test text1 == text2
            @test startswith(text1, "Must fix:")
        finally
            rm(dir, recursive = true, force = true)
        end
    end
end

@testset "json format corpus" begin
    cd(ROOT) do
        dir = mktempdir()
        out1 = joinpath(dir, "json1.txt")
        out2 = joinpath(dir, "json2.txt")
        try
            @test AgentRuleLint.cli_main(
                ["check", "--format=json", "--output", out1, "test/corpus"],
            ) == 1
            @test AgentRuleLint.cli_main(
                ["check", "--format=json", "--output", out2, "test/corpus"],
            ) == 1
            text1 = read(out1, String)
            text2 = read(out2, String)
            @test !isempty(text1)
            @test text1 == text2
            first_line = first(split(strip(text1), '\n'; keepempty = false))
            @test startswith(first_line, "{\"config_source\"")
        finally
            rm(dir, recursive = true, force = true)
        end
    end
end
