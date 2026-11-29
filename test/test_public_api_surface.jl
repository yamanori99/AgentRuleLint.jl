using Test

const _EXPECTED_PUBLIC = Set{Symbol}(
    [
        :check,
        :CheckResult,
        :Violation,
        :Span,
        :RuleSpec,
        :ConfigError,
        :GitError,
        :SourceError,
        :InternalError,
        :config_schema,
        :output_schema,
        :write_schemas,
    ]
)

@testset "public API surface" begin
    @testset "no exported names besides the module" begin
        syms = names(AgentRuleLint; all = true, imported = false)
        exported = [s for s in syms if Base.isexported(AgentRuleLint, s)]
        @test exported == [:AgentRuleLint]
    end

    @testset "public names match the supported API list" begin
        syms = names(AgentRuleLint; all = true, imported = false)
        public = Set(s for s in syms if Base.ispublic(AgentRuleLint, s) && s != :AgentRuleLint)
        @test public == _EXPECTED_PUBLIC
    end
end
