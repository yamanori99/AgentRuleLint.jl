using Test

@testset "JuliaSyntax ParseError does not collide with AgentRuleLint" begin
    @test !isdefined(AgentRuleLint, :ParseError)
    @test isdefined(AgentRuleLint, :SourceError)
    @test getfield(AgentRuleLint, :SourceError) isa Type

    m = Module()
    Base.eval(
        m,
        quote
            using JuliaSyntax
            using AgentRuleLint
        end,
    )
    @test isdefined(JuliaSyntax, :ParseError)
    js_pe = getfield(JuliaSyntax, :ParseError)
    @test js_pe isa Type
    @test js_pe !== AgentRuleLint.SourceError
    @test !isdefined(m, :ParseError) || getfield(m, :ParseError) === js_pe
    @test !isdefined(m, :SourceError)
end
