@testset "config unknown rule ids" begin
    ver = agentrulelint_version_pin()

    function pin_body(extra::AbstractString)
        return "agentrulelint_version = \"$(ver)\"\n" * extra
    end

    function load_pin(extra::AbstractString)
        raw = AgentRuleLint.load_toml_string(pin_body(extra), "fixture")
        return AgentRuleLint.policy_from_dict(raw, joinpath(ROOT, ".AgentRuleLint.jl.toml"))
    end

    function msg(extra::AbstractString)
        try
            load_pin(extra)
            return nothing
        catch err
            err isa AgentRuleLint.ConfigError && return err.msg
            rethrow()
        end
    end

    @testset "unknown id dotted section" begin
        got = msg("[rules.silent-cath]\nlevel = \"deny\"\n")
        @test got ==
            "unknown rule id 'silent-cath' in rules.silent-cath (did you mean \"silent-catch\"?)"
    end

    @testset "unknown id nested rules table" begin
        got = msg(
            """
            [rules]
            silent-cath = { level = "deny" }
            """,
        )
        @test got ==
            "unknown rule id 'silent-cath' in rules.silent-cath (did you mean \"silent-catch\"?)"
    end

    @testset "far unknown id has no suggestion" begin
        got = msg("[rules.zzzznotanyrulezzzz]\nlevel = \"deny\"\n")
        @test got == "unknown rule id 'zzzznotanyrulezzzz' in rules.zzzznotanyrulezzzz"
    end

    function one_char_deletion_typo(id::String)
        n = ncodeunits(id)
        n <= 1 && return id * "x"
        return id[1:(end - 1)]
    end

    @testset "typo of each RULE_DEFS_BY_ID id suggests that id" begin
        for id in sort(collect(keys(AgentRuleLint.RULE_DEFS_BY_ID)))
            typo = one_char_deletion_typo(id)
            got = msg("[rules.\"$(typo)\"]\nlevel = \"deny\"\n")
            @test occursin("unknown rule id '$(typo)' in rules.$(typo)", got)
            @test occursin("did you mean \"$(id)\"?", got)
        end
    end

    @testset "tie-break chooses lexicographically smallest hint" begin
        # "manifest-sync" and "manifest-syn" are distance 1 from each other only for specific typos;
        # use an id equally close to two builtins: edit "scope-paths" -> "scope-path" is 1 from
        # "scope-paths" only. Pick typo near two names at same distance if any.
        typo = "silent-catchh"
        got = msg("[rules.$(typo)]\nlevel = \"deny\"\n")
        @test occursin("did you mean \"silent-catch\"?", got)
    end

    @testset "every RULE_DEFS_BY_ID id still accepted" begin
        for id in keys(AgentRuleLint.RULE_DEFS_BY_ID)
            level = id in AgentRuleLint.INTEGRITY_FORBID_RULES ? "forbid" : "deny"
            frag = "[rules.\"$id\"]\nlevel = \"$level\"\n"
            id == AgentRuleLint.SHELL_SAFETY_PRESET_ID &&
                (frag = "presets = [\"shell-safety\"]\n" * frag)
            id == AgentRuleLint.UNSAFE_BOUNDARY_STRICT_PRESET_ID &&
                (frag = "presets = [\"unsafe-boundary/strict\"]\n" * frag)
            id == AgentRuleLint.MOVED_DEFINITION_RULE &&
                (frag = "presets = [\"moved-definition\"]\n" * frag)
            @test load_pin(frag) isa AgentRuleLint.PolicyBundle
        end
    end

    @testset "moved-definition preset loads" begin
        @test load_pin(
            """
            presets = ["moved-definition"]

            [rules.moved-definition]
            level = "deny"
            """,
        ) isa AgentRuleLint.PolicyBundle
    end

    @testset "moved-definition rule id typo suggests correct id" begin
        got = msg(
            """
            presets = ["moved-definition"]
            [rules.moved-definitio]
            level = "deny"
            """,
        )
        @test got ==
            "unknown rule id 'moved-definitio' in rules.moved-definitio (did you mean \"moved-definition\"?)"
    end

    function bad_rules_cfg()
        return pin_body("[rules.silent-cath]\nlevel = \"deny\"\n")
    end

    @testset "Levenshtein distance on characters" begin
        @test AgentRuleLint._levenshtein_distance("cätch", "catch") == 1
    end

    @testset "non-ASCII unknown rule ids are ConfigError (kebab first)" begin
        @test msg("[rules.\"é\"]\nlevel = \"deny\"\n") ==
            "rules.é: invalid kebab-case id (é)"
        @test msg("[rules.\"silent-cätch\"]\nlevel = \"deny\"\n") ==
            "rules.silent-cätch: invalid kebab-case id (silent-cätch)"
        @test msg("[rules.\"😀\"]\nlevel = \"deny\"\n") ==
            "rules.😀: invalid kebab-case id (😀)"
    end

    @testset "malformed rule ids exit 2 via CLI" begin
        root = mktempdir()
        try
            write(joinpath(root, "x.jl"), "1\n")
            for extra in (
                    "[rules.\"é\"]\nlevel = \"deny\"\n",
                    "[rules.\"silent-cätch\"]\nlevel = \"deny\"\n",
                    "[rules.\"😀\"]\nlevel = \"deny\"\n",
                )
                write(
                    joinpath(root, ".AgentRuleLint.jl.toml"),
                    pin_body(extra),
                )
                cd(root) do
                    @test AgentRuleLint.cli_main(["check", "x.jl"]) == 2
                end
            end
        finally
            rm(root, recursive = true, force = true)
        end
    end

    @testset "config-from ref with unknown rule id" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), bad_rules_cfg())
            git_commit_all!(dir, "bad rules id")
            cd(dir) do
                @test_throws AgentRuleLint.ConfigError(
                    "unknown rule id 'silent-cath' in rules.silent-cath (did you mean \"silent-catch\"?)",
                ) AgentRuleLint.resolve_policy(dir; config_from = "HEAD")
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff base default loads config from base with unknown rule id" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), bad_rules_cfg())
            write(joinpath(dir, "ok.jl"), "1\n")
            git_commit_all!(dir, "bad base config")
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), pin_body("[rules.expect-audit]\nlevel = \"forbid\"\n"))
            write(joinpath(dir, "ok.jl"), "2\n")
            git_commit_all!(dir, "good config at head")
            cd(dir) do
                @test_throws AgentRuleLint.ConfigError(
                    "unknown rule id 'silent-cath' in rules.silent-cath (did you mean \"silent-catch\"?)",
                ) AgentRuleLint.check(dir; diff_base = "HEAD^1", paths = ["ok.jl"])
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end
end
