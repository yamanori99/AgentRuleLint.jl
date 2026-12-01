# Pinned config loader accept/reject messages (literals from main's loader output).
# No references to config key tables — safe to run against origin/main's src/.

@testset "config loader pins" begin
    function pkg_ver()
        return agentrulelint_version_pin()
    end

    function load_cfg(extra::AbstractString)
        body = "agentrulelint_version = \"$(pkg_ver())\"\n" * extra
        raw = AgentRuleLint.load_toml_string(body, "fixture")
        return AgentRuleLint.policy_from_dict(raw, joinpath(ROOT, ".AgentRuleLint.jl.toml"))
    end

    function load_cfg_raw(body::AbstractString)
        raw = AgentRuleLint.load_toml_string(body, "fixture")
        return AgentRuleLint.policy_from_dict(raw, joinpath(ROOT, ".AgentRuleLint.jl.toml"))
    end

    function config_msg(extra::AbstractString)
        try
            load_cfg(extra)
            return nothing
        catch err
            err isa AgentRuleLint.ConfigError && return err.msg
            rethrow()
        end
    end

    function config_msg_raw(body::AbstractString)
        try
            load_cfg_raw(body)
            return nothing
        catch err
            err isa AgentRuleLint.ConfigError && return err.msg
            rethrow()
        end
    end

    @testset "unknown rules.<id>" begin
        @test config_msg("[rules.silent-cath]\nlevel = \"deny\"\n") ==
            "unknown rule id 'silent-cath' in rules.silent-cath (did you mean \"silent-catch\"?)"
        @test config_msg(
            """
            [rules]
            silent-cath = { level = "deny" }
            """,
        ) == "unknown rule id 'silent-cath' in rules.silent-cath (did you mean \"silent-catch\"?)"
    end

    @testset "top level" begin
        @test load_cfg("") isa AgentRuleLint.PolicyBundle
        @test config_msg("nope = 1\n") ==
            "unknown config key 'nope' in .AgentRuleLint.jl.toml"
        @test config_msg("default_format = \"xml\"\n") ==
            "default_format was removed from .AgentRuleLint.jl.toml (use agentrulelint check --format human|json)"
        @test config_msg("max_hits_per_rule = \"twenty\"\n") ==
            "max_hits_per_rule was removed from .AgentRuleLint.jl.toml (not supported)"
        @test config_msg("max_hits_per_rule = 5\n") ==
            "max_hits_per_rule was removed from .AgentRuleLint.jl.toml (not supported)"
        @test config_msg("exit_severity = \"allow\"\n") ==
            "unknown exit_severity 'allow' in .AgentRuleLint.jl.toml (expected forbid|deny|warn)"
        @test config_msg("presets = [\"nope\"]\n") == "unknown preset 'nope' in presets"
        @test load_cfg(
            """
            exit_severity = \"deny\"
            presets = [\"shell-safety\"]
            project_rules = []
            """,
        ) isa AgentRuleLint.PolicyBundle
    end

    @testset "rules common (manifest-sync)" begin
        @test load_cfg("[rules.manifest-sync]\nlevel = \"warn\"\n") isa AgentRuleLint.PolicyBundle
        @test config_msg("[rules.manifest-sync]\nlevel = \"deny\"\nbad = 1\n") ==
            "unknown key 'bad' in rules.manifest-sync"
        @test config_msg("[rules.manifest-sync]\nlevel = \"mystery\"\n") ==
            "unknown rule level 'mystery' in rules.manifest-sync.level (expected forbid|deny|warn|allow)"
    end

    @testset "rules expect-audit" begin
        @test load_cfg(
            """
            [rules.expect-audit]
            level = \"forbid\"
            on_allow_rule = \"warn\"
            """,
        ) isa AgentRuleLint.PolicyBundle
        @test config_msg("[rules.expect-audit]\nlevel = \"forbid\"\ntypo = 1\n") ==
            "unknown key 'typo' in rules.expect-audit"
        @test config_msg("[rules.expect-audit]\nlevel = \"forbid\"\non_allow_rule = \"nope\"\n") ==
            "unknown on_allow_rule 'nope' in rules.expect-audit.on_allow_rule (expected forbid|deny|warn|allow)"
    end

    @testset "rules silent-catch" begin
        @test load_cfg(
            """
            [rules.silent-catch]
            level = \"deny\"
            warn_counts_as_handling = true
            """,
        ) isa AgentRuleLint.PolicyBundle
        @test config_msg("[rules.silent-catch]\nlevel = \"deny\"\ntypo = 1\n") ==
            "unknown key 'typo' in rules.silent-catch"
        @test config_msg(
            "[rules.silent-catch]\nlevel = \"deny\"\nwarn_counts_as_handling = 1\n",
        ) == "expected boolean for rules.silent-catch.warn_counts_as_handling (got Int64)"
    end

    @testset "rules unsafe-boundary" begin
        @test load_cfg(
            """
            [rules.unsafe-boundary]
            level = \"deny\"
            allow_modules = [\"Foo\"]
            allow_globs = [\"src/*.jl\"]
            """,
        ) isa AgentRuleLint.PolicyBundle
        @test config_msg("[rules.unsafe-boundary]\nlevel = \"deny\"\ntypo = 1\n") ==
            "unknown key 'typo' in rules.unsafe-boundary"
        @test config_msg(
            "[rules.unsafe-boundary]\nlevel = \"deny\"\nallow_modules = \"x\"\n",
        ) == "rules.unsafe-boundary.allow_modules must be an array"
    end

    @testset "rules protected-paths and paths[]" begin
        @test load_cfg(
            """
            [rules.protected-paths]
            level = \"forbid\"
            project_toml_policy = \"semantic\"
            [[rules.protected-paths.paths]]
            glob = \"x.toml\"
            reason = \"test\"
            on = [\"modified\"]
            """,
        ) isa AgentRuleLint.PolicyBundle
        @test config_msg("[rules.protected-paths]\nlevel = \"forbid\"\nextra = 1\n") ==
            "unknown key 'extra' in rules.protected-paths"
        @test config_msg(
            """
            [rules.protected-paths]
            level = \"forbid\"
            [[rules.protected-paths.paths]]
            glob = \"x\"
            reason = \"r\"
            bogus = 1
            """,
        ) == "unknown key 'bogus' in rules.protected-paths.paths[1]"
        @test config_msg(
            """
            [rules.protected-paths]
            level = \"forbid\"
            project_toml_policy = \"strict\"
            """,
        ) == "unknown project_toml_policy 'strict' in rules.protected-paths (expected semantic)"
        @test config_msg(
            """
            [rules.protected-paths]
            level = \"forbid\"
            [[rules.protected-paths.paths]]
            glob = \"x\"
            reason = \"r\"
            on = [\"bogus\"]
            """,
        ) ==
            "unknown protected-paths change type 'bogus' in rules.protected-paths.paths[1].on[1]"
    end

    @testset "preset rule tables" begin
        @test config_msg(
            """
            presets = [\"shell-safety\"]
            [rules.\"shell-safety/process-pattern\"]
            level = \"deny\"
            intent = \"i\"
            """,
        ) ==
            "rules.shell-safety/process-pattern.intent must not appear in config (built-in rule text is defined in the package; use agentrulelint explain shell-safety/process-pattern)"
        @test config_msg(
            """
            presets = [\"unsafe-boundary/strict\"]
            [rules.\"unsafe-boundary/strict\"]
            level = \"warn\"
            bad = 1
            """,
        ) == "unknown key 'bad' in rules.unsafe-boundary/strict"
        @test config_msg(
            """
            presets = [\"shell-safety\"]
            [rules.\"shell-safety/process-pattern\"]
            level = \"nope\"
            """,
        ) ==
            "unknown rule level 'nope' in rules.shell-safety/process-pattern.level (expected forbid|deny|warn|allow)"
    end

    @testset "project_rules" begin
        @test load_cfg(
            """
            [[project_rules]]
            id = \"my-rule\"
            level = \"deny\"
            paths = [\"src/**\"]
            forbid_literals = [\"SECRET\"]
            intent = \"i\"
            do_not = \"d\"
            """,
        ) isa AgentRuleLint.PolicyBundle
        @test config_msg(
            """
            [[project_rules]]
            id = \"my-rule\"
            level = \"deny\"
            paths = []
            forbid_literals = []
            extra = 1
            """,
        ) == "unknown key 'extra' in project_rules[1]"
        @test config_msg(
            """
            [[project_rules]]
            id = \"MyRule\"
            level = \"deny\"
            paths = []
            forbid_literals = []
            """,
        ) == "project_rules[1]: invalid kebab-case id (MyRule)"
    end

    @testset "required agentrulelint_version" begin
        ver = pkg_ver()
        @test config_msg_raw("") == "missing key 'agentrulelint_version' in .AgentRuleLint.jl.toml"
        @test load_cfg_raw("agentrulelint_version = \"$(ver)\"\n") isa AgentRuleLint.PolicyBundle
    end
end
