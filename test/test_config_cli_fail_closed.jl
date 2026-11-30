@testset "config and CLI fail-closed" begin
    function minimal_config(extra::AbstractString = "")
        v = agentrulelint_version_pin()
        """
        agentrulelint_version = \"$(v)\"
        $extra
        """
    end

    @testset "config unknown top-level key" begin
        root = mktempdir()
        try
            write(joinpath(root, ".AgentRuleLint.jl.toml"), minimal_config("oops = true\n"))
            @test_throws AgentRuleLint.ConfigError AgentRuleLint.check(root)
        finally
            rm(root, recursive = true, force = true)
        end
    end

    @testset "config unknown rules table key" begin
        root = mktempdir()
        try
            cfg = minimal_config(
                """
                [rules.expect-audit]
                level = \"forbid\"
                typo = true
                """,
            )
            write(joinpath(root, ".AgentRuleLint.jl.toml"), cfg)
            @test_throws AgentRuleLint.ConfigError AgentRuleLint.check(root)
        finally
            rm(root, recursive = true, force = true)
        end
    end

    @testset "config unknown project_rules key" begin
        root = mktempdir()
        try
            cfg = minimal_config(
                """
                [[project_rules]]
                id = \"x\"
                level = \"deny\"
                paths = []
                forbid_literals = []
                extra = 1
                """,
            )
            write(joinpath(root, ".AgentRuleLint.jl.toml"), cfg)
            @test_throws AgentRuleLint.ConfigError AgentRuleLint.check(root)
        finally
            rm(root, recursive = true, force = true)
        end
    end

    @testset "integrity rules require level forbid" begin
        root = mktempdir()
        try
            for (rule, extra) in (
                    ("protected-paths", ""),
                    ("ceiling-ratchet", ""),
                    ("scope-paths", ""),
                )
                cfg = minimal_config(
                    """
                    [rules.$rule]
                    level = \"allow\"
                    $extra
                    """,
                )
                write(joinpath(root, ".AgentRuleLint.jl.toml"), cfg)
                err = try
                    AgentRuleLint.check(root)
                    nothing
                catch e
                    e
                end
                @test err isa AgentRuleLint.ConfigError
                @test occursin("must be forbid", sprint(showerror, err))
            end
        finally
            rm(root, recursive = true, force = true)
        end
    end

    @testset "config unknown rule level" begin
        root = mktempdir()
        try
            cfg = minimal_config(
                """
                [rules.expect-audit]
                level = \"mystery\"
                """,
            )
            write(joinpath(root, ".AgentRuleLint.jl.toml"), cfg)
            @test_throws AgentRuleLint.ConfigError AgentRuleLint.check(root)
        finally
            rm(root, recursive = true, force = true)
        end
    end

    @testset "config unknown preset" begin
        root = mktempdir()
        try
            write(
                joinpath(root, ".AgentRuleLint.jl.toml"),
                minimal_config("presets = [\"not-a-real-preset\"]\n"),
            )
            @test_throws AgentRuleLint.ConfigError AgentRuleLint.check(root)
        finally
            rm(root, recursive = true, force = true)
        end
    end

    @testset "config invalid default_format" begin
        root = mktempdir()
        try
            write(
                joinpath(root, ".AgentRuleLint.jl.toml"),
                minimal_config("default_format = \"xml\"\n"),
            )
            @test_throws AgentRuleLint.ConfigError AgentRuleLint.check(root)
        finally
            rm(root, recursive = true, force = true)
        end
    end

    @testset "config default_format agent removed" begin
        root = mktempdir()
        try
            write(
                joinpath(root, ".AgentRuleLint.jl.toml"),
                minimal_config("default_format = \"agent\"\n"),
            )
            @test_throws AgentRuleLint.ConfigError AgentRuleLint.check(root)
        finally
            rm(root, recursive = true, force = true)
        end
    end

    @testset "config invalid on_allow_rule" begin
        root = mktempdir()
        try
            cfg = minimal_config(
                """
                [rules.expect-audit]
                level = \"forbid\"
                on_allow_rule = \"nope\"
                """,
            )
            write(joinpath(root, ".AgentRuleLint.jl.toml"), cfg)
            @test_throws AgentRuleLint.ConfigError AgentRuleLint.check(root)
        finally
            rm(root, recursive = true, force = true)
        end
    end

    @testset "CLI unknown flag" begin
        cd(ROOT) do
            @test AgentRuleLint.cli_main(["check", "--bogus"]) == 2
        end
    end

    @testset "CLI invalid format" begin
        cd(ROOT) do
            @test AgentRuleLint.cli_main(["check", "--format", "xml"]) == 2
            @test AgentRuleLint.cli_main(["check", "--format=yaml"]) == 2
            @test AgentRuleLint.cli_main(["check", "--format", "agent"]) == 2
        end
    end

    @testset "CLI check rejects --write" begin
        cd(ROOT) do
            @test AgentRuleLint.cli_main(["check", "--write"]) == 2
        end
    end

    @testset "CLI ratchet requires --write" begin
        cd(ROOT) do
            @test AgentRuleLint.cli_main(["ratchet"]) == 2
            mktemp() do help_path, help_io
                code = redirect_stdout(help_io) do
                    AgentRuleLint.cli_main(["ratchet", "--help"])
                end
                flush(help_io)
                help = read(help_path, String)
                @test code == 0
                @test occursin("check findings do not change the exit code", help)
            end
        end
    end

    @testset "emit format uses check policy not disk reload" begin
        dir = abspath(mktempdir())
        try
            ver = agentrulelint_version_pin()
            cfg_head = """
            agentrulelint_version = \"$(ver)\"
            default_format = \"json\"
            """
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg_head)
            write(joinpath(dir, "ok.jl"), "1\n")
            run_git_cmd(dir, "init", "-q", "-b", "main"; cwd = dir)
            run_git_cmd(dir, "config", "user.email", "j@test"; cwd = dir)
            run_git_cmd(dir, "config", "user.name", "t"; cwd = dir)
            run_git_cmd(dir, "add", "."; cwd = dir)
            git_commit_all!(dir, "c")
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                "agentrulelint_version = \"$(ver)\"\ndefault_format = \"human\"\n",
            )
            res = AgentRuleLint.check(dir; config_from = "HEAD", paths = ["ok.jl"])
            @test res.default_format == AgentRuleLint.OutputFormat.JSON
            out = joinpath(dir, "emit.txt")
            cd(dir) do
                @test AgentRuleLint.cli_main(["check", "--config-from", "HEAD", "ok.jl", "--output", out]) == 0
            end
            body = read(out, String)
            @test occursin("\"type\":\"header\"", replace(body, " " => ""))
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "CLI default_format from config" begin
        root = mktempdir()
        try
            write(joinpath(root, "sample.jl"), "x = 1\n")
            write(
                joinpath(root, ".AgentRuleLint.jl.toml"),
                minimal_config("default_format = \"json\"\n"),
            )
            out = joinpath(root, "out.txt")
            cd(root) do
                @test AgentRuleLint.cli_main(["check", "sample.jl", "--output", out]) == 0
                body = read(out, String)
                @test occursin("\"type\":\"header\"", replace(body, " " => ""))
            end
        finally
            rm(root, recursive = true, force = true)
        end
    end

    @testset "CLI --format overrides config default_format" begin
        root = mktempdir()
        try
            write(joinpath(root, "sample.jl"), "x = 1\n")
            write(
                joinpath(root, ".AgentRuleLint.jl.toml"),
                minimal_config("default_format = \"json\"\n"),
            )
            out = joinpath(root, "out.txt")
            cd(root) do
                @test AgentRuleLint.cli_main(["check", "sample.jl", "--format", "human", "--output", out]) == 0
                body = read(out, String)
                @test !occursin("\"type\":\"header\"", replace(body, " " => ""))
                lines = split(strip(body), '\n'; keepempty = false)
                verdict = lines[end]
                @test verdict == "PASSED (exit 0): no findings"
            end
        finally
            rm(root, recursive = true, force = true)
        end
    end

    @testset "silent-catch warn_counts_as_handling requires boolean" begin
        for raw in ("warn_counts_as_handling = \"true\"", "warn_counts_as_handling = 1")
            root = mktempdir()
            try
                cfg = minimal_config(
                    """
                    [rules.silent-catch]
                    level = \"deny\"
                    $raw
                    """,
                )
                write(joinpath(root, ".AgentRuleLint.jl.toml"), cfg)
                write(joinpath(root, "sample.jl"), "x = 1\n")
                @test_throws AgentRuleLint.ConfigError AgentRuleLint.check(root)
                cd(root) do
                    @test AgentRuleLint.cli_main(["check", "sample.jl"]) == 2
                end
            finally
                rm(root, recursive = true, force = true)
            end
        end
    end

    @testset "config max_hits_per_rule type" begin
        root = mktempdir()
        try
            write(
                joinpath(root, ".AgentRuleLint.jl.toml"),
                minimal_config("max_hits_per_rule = \"twenty\"\n"),
            )
            @test_throws AgentRuleLint.ConfigError AgentRuleLint.check(root)
        finally
            rm(root, recursive = true, force = true)
        end
    end

    @testset "CLI unknown command" begin
        cd(ROOT) do
            @test AgentRuleLint.cli_main(["nope"]) == 2
        end
    end
end
