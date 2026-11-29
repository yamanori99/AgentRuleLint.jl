include(joinpath(@__DIR__, "test_config_loader_pins.jl"))

@testset "config key table contracts" begin
    function pkg_ver()
        return agentrulelint_version_pin()
    end

    function load_cfg(extra::AbstractString)
        body = "agentrulelint_version = \"$(pkg_ver())\"\n" * extra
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

    function all_config_key_entries()
        out = AgentRuleLint.ConfigKeyEntry[]
        for entry in AgentRuleLint.TOP_LEVEL_CONFIG_TABLE
            push!(out, entry)
        end
        for entry in AgentRuleLint.PROJECT_RULE_CONFIG_TABLE
            push!(out, entry)
        end
        for entry in AgentRuleLint.PROTECTED_PATH_ENTRY_TABLE
            push!(out, entry)
        end
        for (_, extras) in AgentRuleLint.RULE_EXTRA_CONFIG_TABLE
            append!(out, extras)
        end
        for entry in AgentRuleLint.RULE_COMMON_CONFIG_TABLE
            push!(out, entry)
        end
        return out
    end

    @testset "preset ids keyed by name" begin
        @test AgentRuleLint.SHELL_SAFETY_PRESET_ID ==
            AgentRuleLint.preset_rule_table_id("shell-safety")
        @test AgentRuleLint.UNSAFE_BOUNDARY_STRICT_PRESET_ID ==
            AgentRuleLint.preset_rule_table_id("unsafe-boundary/strict")
        @test AgentRuleLint.KNOWN_PRESET_NAMES == Set(keys(AgentRuleLint.PRESET_RULE_TABLE_IDS))
        for (name, rid) in AgentRuleLint.PRESET_RULE_TABLE_IDS
            @test rid == AgentRuleLint.preset_rule_table_id(name)
        end
    end

    function config_msg_body(body::AbstractString)
        try
            raw = AgentRuleLint.load_toml_string(body, "fixture")
            AgentRuleLint.policy_from_dict(raw, joinpath(ROOT, ".AgentRuleLint.jl.toml"))
            return nothing
        catch err
            err isa AgentRuleLint.ConfigError && return err.msg
            rethrow()
        end
    end

    @testset "required keys reject omission" begin
        err = @test_throws AgentRuleLint.ConfigError AgentRuleLint.policy_from_dict(
            AgentRuleLint.load_toml_string("", "fixture"),
            joinpath(ROOT, ".AgentRuleLint.jl.toml"),
        )
        @test err.value.msg == "missing key 'agentrulelint_version' in .AgentRuleLint.jl.toml"
        @test config_msg(
            """
            [[project_rules]]
            level = \"deny\"
            paths = []
            forbid_literals = []
            """,
        ) == "missing key 'id' in project_rules[1]"
        @test config_msg(
            """
            [rules.protected-paths]
            level = \"forbid\"
            [[rules.protected-paths.paths]]
            reason = \"r\"
            """,
        ) == "missing key 'glob' in rules.protected-paths.paths[1]"
        @test config_msg(
            """
            [rules.protected-paths]
            level = \"forbid\"
            [[rules.protected-paths.paths]]
            glob = \"a\"
            """,
        ) == "missing key 'reason' in rules.protected-paths.paths[1]"
    end

    @testset "optional keys accept omission" begin
        @test load_cfg("[rules.manifest-sync]\n") isa AgentRuleLint.PolicyBundle
        @test load_cfg("[rules.expect-audit]\nlevel = \"forbid\"\n") isa AgentRuleLint.PolicyBundle
        @test load_cfg("[rules.silent-catch]\nlevel = \"deny\"\n") isa AgentRuleLint.PolicyBundle
        @test load_cfg("[rules.unsafe-boundary]\nlevel = \"deny\"\n") isa AgentRuleLint.PolicyBundle
        @test load_cfg(
            """
            [rules.protected-paths]
            level = \"forbid\"
            """,
        ) isa AgentRuleLint.PolicyBundle
        @test load_cfg(
            """
            [[project_rules]]
            id = \"x\"
            paths = []
            forbid_literals = []
            """,
        ) isa AgentRuleLint.PolicyBundle
    end

    @testset "wrong kind per table entry (loader)" begin
        _CASES = Pair{AgentRuleLint.ConfigValueKind.T, Tuple{String, String}}[
            AgentRuleLint.ConfigValueKind.STRING =>
                ("[rules.manifest-sync]\nintent = 1\n", "expected string for 'intent'"),
            AgentRuleLint.ConfigValueKind.LEVEL => (
                "[rules.manifest-sync]\nlevel = \"mystery\"\n",
                "unknown rule level 'mystery' in rules.manifest-sync.level",
            ),
            AgentRuleLint.ConfigValueKind.OUTPUT_FORMAT => (
                "default_format = \"xml\"\n",
                "unknown default_format 'xml' in .AgentRuleLint.jl.toml",
            ),
            AgentRuleLint.ConfigValueKind.EXIT_SEVERITY => (
                "exit_severity = \"allow\"\n",
                "unknown exit_severity 'allow' in .AgentRuleLint.jl.toml",
            ),
            AgentRuleLint.ConfigValueKind.INTEGER =>
                ("max_hits_per_rule = \"twenty\"\n", "max_hits_per_rule must be an integer"),
            AgentRuleLint.ConfigValueKind.BOOL => (
                "[rules.silent-catch]\nlevel = \"deny\"\nwarn_counts_as_handling = 1\n",
                "expected boolean for rules.silent-catch.warn_counts_as_handling",
            ),
            AgentRuleLint.ConfigValueKind.STRING_ARRAY => (
                "[rules.unsafe-boundary]\nlevel = \"deny\"\nallow_modules = \"x\"\n",
                "rules.unsafe-boundary.allow_modules must be an array",
            ),
            AgentRuleLint.ConfigValueKind.VERSION_PIN => (
                "agentrulelint_version = 1\n",
                "expected string for 'agentrulelint_version' in .AgentRuleLint.jl.toml",
            ),
            AgentRuleLint.ConfigValueKind.PRESET_LIST => (
                "presets = \"shell-safety\"\n",
                "presets must be an array",
            ),
            AgentRuleLint.ConfigValueKind.PROJECT_RULES => (
                "project_rules = \"no\"\n",
                "project_rules must be an array",
            ),
            AgentRuleLint.ConfigValueKind.ON_ALLOW_RULE => (
                "[rules.expect-audit]\nlevel = \"forbid\"\non_allow_rule = \"nope\"\n",
                "unknown on_allow_rule 'nope' in rules.expect-audit.on_allow_rule",
            ),
            AgentRuleLint.ConfigValueKind.WARN_COUNTS_AS_HANDLING => (
                "[rules.silent-catch]\nlevel = \"deny\"\nwarn_counts_as_handling = 1\n",
                "expected boolean for rules.silent-catch.warn_counts_as_handling",
            ),
            AgentRuleLint.ConfigValueKind.PROJECT_TOML_POLICY => (
                "[rules.protected-paths]\nlevel = \"forbid\"\nproject_toml_policy = \"strict\"\n",
                "unknown project_toml_policy 'strict' in rules.protected-paths",
            ),
            AgentRuleLint.ConfigValueKind.PROTECTED_PATHS_ARRAY => (
                "[rules.protected-paths]\nlevel = \"forbid\"\npaths = \"x\"\n",
                "protected-paths.paths must be an array",
            ),
            AgentRuleLint.ConfigValueKind.PROTECTED_PATH_ON => (
                """
                [rules.protected-paths]
                level = \"forbid\"
                [[rules.protected-paths.paths]]
                glob = \"a\"
                reason = \"r\"
                on = \"added\"
                """,
                "rules.protected-paths.paths[1].on must be an array",
            ),
            AgentRuleLint.ConfigValueKind.RULE_ID => (
                "[[project_rules]]\nid = 1\npaths = []\nforbid_literals = []\n",
                "expected string for 'id' in project_rules[1]",
            ),
        ]
        covered = Set{AgentRuleLint.ConfigValueKind.T}()
        for (kind, (fragment, needle)) in _CASES
            push!(covered, kind)
            msg = if kind == AgentRuleLint.ConfigValueKind.VERSION_PIN
                config_msg_body(fragment)
            else
                config_msg(fragment)
            end
            msg === nothing && error("expected ConfigError for kind $kind")
            @test occursin(needle, msg)
        end
        for kind in instances(AgentRuleLint.ConfigValueKind.T)
            @test kind in covered
        end
        seen = Set{AgentRuleLint.ConfigValueKind.T}()
        for entry in all_config_key_entries()
            entry.kind in seen && continue
            push!(seen, entry.kind)
            @test entry.kind in covered
        end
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
                elseif extra.key == "heuristic_self_equality_level"
                    "[rules.$id]\nlevel = \"deny\"\nheuristic_self_equality_level = \"warn\"\n"
                elseif extra.key == "broad_exception_types_level"
                    "[rules.$id]\nlevel = \"deny\"\nbroad_exception_types_level = \"warn\"\n"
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
end
