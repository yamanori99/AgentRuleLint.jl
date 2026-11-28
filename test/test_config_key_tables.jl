@testset "config key tables (pinned loader behavior)" begin
    function pkg_ver()
        return string(pkgversion(AgentRuleLint))
    end

    function load_cfg(extra::AbstractString)
        body = "agentrulelint_version = \"=$(pkg_ver())\"\n" * extra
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

    _LEVEL_WIRE = AgentRuleLint.config_enum_wire_names(AgentRuleLint.Level.T)
    _FORMAT_WIRE = AgentRuleLint.config_enum_wire_names(AgentRuleLint.OutputFormat.T)
    _EXIT_WIRE = AgentRuleLint.config_exit_severity_wire_names()

    @testset "top level" begin
        @test load_cfg("") isa AgentRuleLint.PolicyBundle
        @test config_msg("nope = 1\n") ==
            "unknown config key 'nope' in .AgentRuleLint.jl.toml"
        @test config_msg("default_format = \"xml\"\n") ==
            "unknown default_format 'xml' in .AgentRuleLint.jl.toml (expected $_FORMAT_WIRE)"
        @test config_msg("max_hits_per_rule = \"twenty\"\n") == "max_hits_per_rule must be an integer"
        @test config_msg("exit_severity = \"allow\"\n") ==
            "unknown exit_severity 'allow' in .AgentRuleLint.jl.toml (expected $_EXIT_WIRE)"
        @test config_msg("presets = [\"nope\"]\n") == "unknown preset 'nope' in presets"
        @test load_cfg(
            """
            default_format = \"json\"
            exit_severity = \"deny\"
            max_hits_per_rule = 5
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
            "unknown rule level 'mystery' in rules.manifest-sync.level (expected $_LEVEL_WIRE)"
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
            "unknown on_allow_rule 'nope' in rules.expect-audit.on_allow_rule (expected $_LEVEL_WIRE)"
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
        @test load_cfg(
            """
            presets = [\"shell-safety\"]
            [rules.\"shell-safety/process-pattern\"]
            level = \"deny\"
            intent = \"i\"
            """,
        ) isa AgentRuleLint.PolicyBundle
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
            "unknown rule level 'nope' in rules.shell-safety/process-pattern.level (expected $_LEVEL_WIRE)"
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

    @testset "every table key is loadable in some config" begin
        for entry in AgentRuleLint.TOP_LEVEL_CONFIG_TABLE
            entry.key == "agentrulelint_version" && continue
            entry.key == "project_rules" && continue
            extra = if entry.key == "default_format"
                "default_format = \"human\"\n"
            elseif entry.key == "exit_severity"
                "exit_severity = \"warn\"\n"
            elseif entry.key == "max_hits_per_rule"
                "max_hits_per_rule = 3\n"
            elseif entry.key == "presets"
                "presets = [\"shell-safety\"]\n"
            else
                ""
            end
            @test load_cfg(extra) isa AgentRuleLint.PolicyBundle
        end
        @test load_cfg(
            """
            [[project_rules]]
            id = \"sample-rule\"
            level = \"warn\"
            paths = [\"a.jl\"]
            forbid_literals = [\"x\"]
            intent = \"i\"
            do_not = \"d\"
            """,
        ) isa AgentRuleLint.PolicyBundle
        for (id, extras) in AgentRuleLint.RULE_EXTRA_CONFIG_TABLE
            for extra in extras
                frag = if extra.key == "on_allow_rule"
                    "[rules.$id]\nlevel = \"forbid\"\non_allow_rule = \"warn\"\n"
                elseif extra.key == "warn_counts_as_handling"
                    "[rules.$id]\nlevel = \"deny\"\nwarn_counts_as_handling = false\n"
                elseif extra.key == "allow_modules"
                    "[rules.$id]\nlevel = \"deny\"\nallow_modules = []\n"
                elseif extra.key == "allow_globs"
                    "[rules.$id]\nlevel = \"deny\"\nallow_globs = []\n"
                elseif extra.key == "project_toml_policy"
                    "[rules.$id]\nlevel = \"forbid\"\nproject_toml_policy = \"semantic\"\n"
                elseif extra.key == "paths"
                    """
                    [rules.$id]
                    level = \"forbid\"
                    [[rules.$id.paths]]
                    glob = \"a\"
                    reason = \"r\"
                    on = [\"added\"]
                    """
                else
                    error("unhandled extra key $(extra.key)")
                end
                @test load_cfg(frag) isa AgentRuleLint.PolicyBundle
            end
            level_line = id == "protected-paths" ? "level = \"forbid\"\n" : ""
            for common in AgentRuleLint.RULE_COMMON_CONFIG_TABLE
                if common.key == "level"
                    if id == "protected-paths"
                        @test load_cfg("[rules.$id]\nlevel = \"forbid\"\n") isa AgentRuleLint.PolicyBundle
                    else
                        @test load_cfg("[rules.$id]\nlevel = \"deny\"\n") isa AgentRuleLint.PolicyBundle
                    end
                    continue
                end
                val = common.key == "intent" ? "i" : "d"
                frag = "[rules.$id]\n$level_line$(common.key) = \"$val\"\n"
                @test load_cfg(frag) isa AgentRuleLint.PolicyBundle
            end
        end
        @test load_cfg(
            """
            presets = [\"shell-safety\"]
            [rules.\"shell-safety/process-pattern\"]
            level = \"warn\"
            intent = \"i\"
            do_not = \"d\"
            """,
        ) isa AgentRuleLint.PolicyBundle
    end

    @testset "rule ids from RULE_DEFS_BY_ID use common or extra table" begin
        for id in keys(AgentRuleLint.RULE_DEFS_BY_ID)
            table = AgentRuleLint.rule_config_key_table(id)
            names = AgentRuleLint.config_key_names(table)
            @test "level" in names
            id in keys(AgentRuleLint.RULE_EXTRA_CONFIG_TABLE) &&
                @test !isempty(AgentRuleLint.RULE_EXTRA_CONFIG_TABLE[id])
        end
    end

    @testset "preset registry matches KNOWN_PRESET_NAMES" begin
        expected = Set(map(first, AgentRuleLint.ACTIVE_PRESET_REGISTRY))
        @test AgentRuleLint.KNOWN_PRESET_NAMES == expected
        for name in AgentRuleLint.KNOWN_PRESET_NAMES
            @test load_cfg("presets = [\"$name\"]\n") isa AgentRuleLint.PolicyBundle
        end
    end
end
