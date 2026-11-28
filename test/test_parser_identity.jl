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
    end

    @testset "syntax_version matches parseall default" begin
        @test hdr["syntax_version"] == AgentRuleLint.syntax_version_string()
        @test hdr["syntax_version"] == "$(VERSION.major).$(VERSION.minor)"
        @test match(_SYNTAX_VERSION_PATTERN, hdr["syntax_version"]) !== nothing
    end

    @testset "injected parser identity in formatter output" begin
        fake = "JuliaSyntax@9.9.9-ZZZ+deadbeefdead"
        AgentRuleLint.with_parser_identity_override(fake) do
            js = AgentRuleLint.format_json(res)
            line = first(split(js, '\n'))
            @test occursin("\"parser\":\"$fake\"", replace(line, " " => ""))
        end
    end

    @testset "injected identity changes reported parser without swapping packages" begin
        a = "JuliaSyntax@1.0.0-A+aaaaaaaaaaaa"
        b = "JuliaSyntax@2.0.0-B+bbbbbbbbbbbb"
        line_a = AgentRuleLint.with_parser_identity_override(a) do
            first(split(AgentRuleLint.format_json(res), '\n'))
        end
        line_b = AgentRuleLint.with_parser_identity_override(b) do
            first(split(AgentRuleLint.format_json(res), '\n'))
        end
        @test line_a != line_b
        @test occursin(a, line_a)
        @test occursin(b, line_b)
    end

    @testset "syntax_version override" begin
        AgentRuleLint.with_syntax_version_override(VersionNumber(1, 11)) do
            @test AgentRuleLint.syntax_version_string() == "1.11"
            js = AgentRuleLint.format_json(res)
            hdr2 = JSON.parse(first(split(js, '\n')); dicttype = Dict{String, Any})
            @test hdr2["syntax_version"] == "1.11"
        end
    end

    @testset "mutation harness parser VERSION bug (repository source)" begin
        sample = joinpath(@__DIR__, "mutation", "parser_identity_version_bug.jl")
        @test isfile(sample)
    end

    @testset "parseall observes DEFAULT_PARSE_SYNTAX_VERSION" begin
        seen = Ref{Any}(nothing)
        AgentRuleLint.with_parse_source_observer(x -> (seen[] = x)) do
            AgentRuleLint.parse_source("1\n")
        end
        @test seen[] !== nothing
        @test seen[].syntax_version == AgentRuleLint.DEFAULT_PARSE_SYNTAX_VERSION
        @test "$(seen[].syntax_version.major).$(seen[].syntax_version.minor)" == hdr["syntax_version"]
    end
end
