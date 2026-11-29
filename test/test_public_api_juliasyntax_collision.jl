using Test

@testset "JuliaSyntax ParseError does not collide with AgentRuleLint" begin
    using AgentRuleLint

    js = Base.loaded_modules[Base.PkgId(AgentRuleLint.JULIASYNTAX_PKG_UUID, "JuliaSyntax")]

    @test !isdefined(AgentRuleLint, :ParseError)
    @test isdefined(AgentRuleLint, :SourceError)
    @test AgentRuleLint.SourceError isa Type
    @test js.ParseError isa Type
    @test js.ParseError !== AgentRuleLint.SourceError
end
