using AgentRuleLint
using JSON
using Test

const _PARSER_IDENTITY_PATTERN = Regex(AgentRuleLint.PARSER_IDENTITY_PATTERN)
const _SYNTAX_VERSION_PATTERN = Regex(AgentRuleLint.SYNTAX_VERSION_HEADER_PATTERN)

@testset "parser identity and syntax_version header" begin
    v = AgentRuleLint.Violation(
        "r",
        AgentRuleLint.Origin.AGENTRULELINT,
        AgentRuleLint.Level.WARN,
        "x.jl",
        AgentRuleLint.Span(1, 1, 1, 1),
        1,
        "v1:" * repeat("a", 40),
        AgentRuleLint.ExpectStatus.NONE,
        false,
        "m",
        "",
        "",
    )
    cs = AgentRuleLint.ConfigSource(AgentRuleLint.ConfigSourceKind.BUILTIN, "", "", "")
    res = AgentRuleLint.CheckResult([v], true, 0, cs, AgentRuleLint.OutputFormat.JSON, 20, 0, 0)
    hdr = JSON.parse(first(split(AgentRuleLint.format_json(res), '\n')); dicttype = Dict{String, Any})

    @testset "parser identifies loaded JuliaSyntax, not running Julia" begin
        parser = hdr["parser"]
        julia_bug = "JuliaSyntax@$(VERSION.major).$(VERSION.minor)"
        @test parser != julia_bug
        pkgver = split(split(parser, '@')[2], '+')[1]
        @test pkgver != "$(VERSION.major).$(VERSION.minor)"
        @test occursin("+", parser)
        @test match(_PARSER_IDENTITY_PATTERN, parser) !== nothing
        @test parser == AgentRuleLint.parser_rev_string()
    end

    @testset "syntax_version matches parseall default" begin
        @test hdr["syntax_version"] == AgentRuleLint.syntax_version_string()
        @test hdr["syntax_version"] == "$(VERSION.major).$(VERSION.minor)"
        @test match(_SYNTAX_VERSION_PATTERN, hdr["syntax_version"]) !== nothing
    end

    @testset "formatter header uses live parser identity" begin
        line = first(split(AgentRuleLint.format_json(res), '\n'))
        @test occursin("\"parser\":\"$(AgentRuleLint.parser_rev_string())\"", replace(line, " " => ""))
    end

    @testset "parse_source syntax_version kwarg" begin
        seen = Ref{Any}(nothing)
        alt = VersionNumber(1, 11)
        AgentRuleLint.with_parse_source_observer(x -> (seen[] = x)) do
            AgentRuleLint.parse_source("1\n"; syntax_version = alt)
        end
        @test seen[] !== nothing
        @test seen[].syntax_version == alt
        @test seen[].syntax_version != AgentRuleLint.DEFAULT_PARSE_SYNTAX_VERSION ||
            VERSION == alt
    end

    @testset "mutation harness parser VERSION bug (repository source)" begin
        sample = joinpath(@__DIR__, "mutation", "parser_identity_version_bug.jl")
        @test isfile(sample)
    end

    @testset "parseall default matches header syntax_version" begin
        seen = Ref{Any}(nothing)
        AgentRuleLint.with_parse_source_observer(x -> (seen[] = x)) do
            AgentRuleLint.parse_source("1\n")
        end
        @test seen[] !== nothing
        @test seen[].syntax_version == AgentRuleLint.DEFAULT_PARSE_SYNTAX_VERSION
        @test "$(seen[].syntax_version.major).$(seen[].syntax_version.minor)" == hdr["syntax_version"]
    end
end
