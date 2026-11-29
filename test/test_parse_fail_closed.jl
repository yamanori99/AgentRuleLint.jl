@testset "parse fail-closed" begin
    @test_throws AgentRuleLint.SourceError AgentRuleLint.parse_source(
        "x = (\n";
        syntax_version = VERSION,
    )
end
