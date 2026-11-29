using AgentRuleLint
using JSON
using Test

const _DOTTED_AND = "x .&& y\n"

function _write_min_pkg!(dir::AbstractString, compat::Union{Nothing, AbstractString})
    proj = "name = \"TmpPkg\"\nversion = \"0.0.1\"\n"
    if compat !== nothing
        proj *= "[compat]\njulia = $(repr(String(compat)))\n"
    end
    write(joinpath(dir, "Project.toml"), proj)
    write(joinpath(dir, "src.jl"), _DOTTED_AND)
    return dir
end

@testset "target syntax version from [compat] julia" begin
    @testset "resolve_target_syntax_version" begin
        mktempdir() do dir
            _write_min_pkg!(dir, "1.10")
            v, src = AgentRuleLint.resolve_target_syntax_version(dir)
            @test v == v"1.10"
            @test src == AgentRuleLint.SyntaxVersionSource.COMPAT
        end
        mktempdir() do dir
            _write_min_pkg!(dir, "1.10, 1.13")
            v, _ = AgentRuleLint.resolve_target_syntax_version(dir)
            @test v == v"1.10"
        end
        mktempdir() do dir
            _write_min_pkg!(dir, "^1.6")
            v, _ = AgentRuleLint.resolve_target_syntax_version(dir)
            @test v == v"1.6"
        end
        mktempdir() do dir
            _write_min_pkg!(dir, ">= 1.11")
            v, _ = AgentRuleLint.resolve_target_syntax_version(dir)
            @test v == v"1.11"
        end
        mktempdir() do dir
            _write_min_pkg!(dir, "1.13 - 1.14")
            v, _ = AgentRuleLint.resolve_target_syntax_version(dir)
            @test v == v"1.13"
        end
        mktempdir() do dir
            _write_min_pkg!(dir, nothing)
            v, src = AgentRuleLint.resolve_target_syntax_version(dir)
            @test v == VersionNumber(VERSION.major, VERSION.minor, 0)
            @test src == AgentRuleLint.SyntaxVersionSource.RUNNING
        end
        mktempdir() do dir
            _write_min_pkg!(dir, "nonsense")
            @test_throws AgentRuleLint.ConfigError AgentRuleLint.resolve_target_syntax_version(dir)
        end
    end

    @testset "malformed target Project.toml fail closed (#214)" begin
        function _project_path(dir::AbstractString)
            return joinpath(abspath(String(dir)), "Project.toml")
        end
        function _assert_config_error!(dir::AbstractString, proj::AbstractString)
            write(joinpath(dir, "Project.toml"), proj)
            write(joinpath(dir, "src.jl"), _DOTTED_AND)
            project_path = _project_path(dir)
            err = @test_throws AgentRuleLint.ConfigError AgentRuleLint.resolve_target_syntax_version(dir)
            @test occursin(project_path, err.value.msg)
            cd(dir) do
                @test AgentRuleLint.cli_main(["check", "src.jl"]) == 2
            end
            return err.value.msg
        end
        mktempdir() do dir
            body = """
            name = "TmpPkg"
            version = "0.0.1"
            compat = "x"
            """
            msg = _assert_config_error!(dir, body)
            @test occursin("malformed [compat]", msg)
        end
        mktempdir() do dir
            body = """
            name = "TmpPkg"
            version = "0.0.1"
            compat = 1
            """
            msg = _assert_config_error!(dir, body)
            @test occursin("malformed [compat]", msg)
        end
        mktempdir() do dir
            body = """
            name = "TmpPkg"
            version = "0.0.1"
            compat = ["1.10"]
            """
            msg = _assert_config_error!(dir, body)
            @test occursin("malformed [compat]", msg)
        end
        mktempdir() do dir
            body = """
            name = "TmpPkg"
            version = "0.0.1"
            [compat]
            julia = 1
            """
            msg = _assert_config_error!(dir, body)
            @test occursin("expected string for [compat] julia", msg)
        end
        mktempdir() do dir
            body = """
            name = "TmpPkg"
            version = "0.0.1"
            [compat
            julia = "1.10"
            """
            msg = _assert_config_error!(dir, body)
            @test occursin("TOML parse error", msg)
        end
    end

    @testset "missing or julia-less [compat] still uses running Julia (#57)" begin
        mktempdir() do dir
            write(joinpath(dir, "src.jl"), _DOTTED_AND)
            v, src = AgentRuleLint.resolve_target_syntax_version(dir)
            @test v == VersionNumber(VERSION.major, VERSION.minor, 0)
            @test src == AgentRuleLint.SyntaxVersionSource.RUNNING
        end
        mktempdir() do dir
            write(
                joinpath(dir, "Project.toml"),
                """
                name = "TmpPkg"
                version = "0.0.1"
                [compat]
                """,
            )
            write(joinpath(dir, "src.jl"), _DOTTED_AND)
            v, src = AgentRuleLint.resolve_target_syntax_version(dir)
            @test v == VersionNumber(VERSION.major, VERSION.minor, 0)
            @test src == AgentRuleLint.SyntaxVersionSource.RUNNING
        end
        mktempdir() do dir
            _write_min_pkg!(dir, nothing)
            v, src = AgentRuleLint.resolve_target_syntax_version(dir)
            @test v == VersionNumber(VERSION.major, VERSION.minor, 0)
            @test src == AgentRuleLint.SyntaxVersionSource.RUNNING
        end
    end

    @testset "CLI --syntax-version override and validation" begin
        @test AgentRuleLint.parse_syntax_version_cli("1.11") == v"1.11"
        @test_throws AgentRuleLint.ConfigError AgentRuleLint.parse_syntax_version_cli("1")
        @test_throws AgentRuleLint.ConfigError AgentRuleLint.parse_syntax_version_cli("x.y")
        mktempdir() do dir
            _write_min_pkg!(dir, "1.6")
            v, src = AgentRuleLint.resolve_target_syntax_version(dir; cli_syntax_version = "1.11")
            @test v == v"1.11"
            @test src == AgentRuleLint.SyntaxVersionSource.CLI
        end
    end

    @testset "dotted .&& (JuliaSyntax >= 1.7) fails at compat floor" begin
        mktempdir() do dir
            _write_min_pkg!(dir, "1.6")
            @test_throws AgentRuleLint.SourceError AgentRuleLint.check(dir; paths = ["src.jl"])
            ok = AgentRuleLint.check(dir; paths = ["src.jl"], syntax_version_cli = "1.11")
            @test ok isa AgentRuleLint.CheckResult
        end
    end

    @testset "header syntax_version and syntax_version_source" begin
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
        for (sv, src) in (
                ("1.10", AgentRuleLint.SyntaxVersionSource.COMPAT),
                ("$(VERSION.major).$(VERSION.minor)", AgentRuleLint.SyntaxVersionSource.RUNNING),
                ("1.11", AgentRuleLint.SyntaxVersionSource.CLI),
            )
            res = AgentRuleLint.CheckResult(
                [v],
                true,
                0,
                AgentRuleLint.ConfigSource(),
                AgentRuleLint.OutputFormat.JSON,
                20,
                0,
                0;
                syntax_version = sv,
                syntax_version_source = src,
            )
            hdr = JSON.parse(
                first(split(AgentRuleLint.format_json(res), '\n'));
                dicttype = Dict{String, Any},
            )
            @test hdr["syntax_version"] == sv
            @test hdr["syntax_version_source"] == AgentRuleLint.wire_name(src)
        end
    end
end
