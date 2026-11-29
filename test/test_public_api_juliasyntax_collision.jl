using Test

@testset "JuliaSyntax ParseError does not collide with AgentRuleLint" begin
    m = Module()
    Base.eval(
        m,
        quote
            using JuliaSyntax
            using AgentRuleLint
        end,
    )
    @test isdefined(m, :ParseError)
    @test getfield(m, :ParseError) === JuliaSyntax.ParseError
    @test !isdefined(AgentRuleLint, :ParseError)
    @test isdefined(AgentRuleLint, :SourceError)
    @test getfield(AgentRuleLint, :SourceError) isa Type
end
