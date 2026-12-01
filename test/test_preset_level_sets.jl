# Issue #283 step 4: preset contents are frozen level sets derived from RuleDef.

using AgentRuleLint
using Test

const PRESET_LEVELS_GOLDEN = joinpath(ROOT, "test", "goldens", "presets", "levels.txt")

function _pinned_minimal(extra::AbstractString = "")
    v = "$(AgentRuleLint.AGENTRULELINT_VERSION.major).$(AgentRuleLint.AGENTRULELINT_VERSION.minor)"
    return """
    agentrulelint_version = \"$v\"
    $extra
    """
end

function _load_cfg(body::AbstractString)
    raw = AgentRuleLint.load_toml_string(body, AgentRuleLint.CONFIG_FILENAME)
    return AgentRuleLint.policy_from_dict(raw, joinpath(ROOT, AgentRuleLint.CONFIG_FILENAME))
end

@testset "frozen preset level sets (#283 step 4)" begin
    @testset "golden pins every rule preset" begin
        got = AgentRuleLint.format_frozen_preset_levels_golden()
        want = read(PRESET_LEVELS_GOLDEN, String)
        @test got == want
        for name in keys(AgentRuleLint.PRESET_RULE_TABLE_IDS)
            @test haskey(AgentRuleLint.FROZEN_PRESET_LEVEL_SETS, String(name))
        end
    end

    @testset "levels derive from RuleDef.default_level" begin
        for (name, pairs) in AgentRuleLint.FROZEN_PRESET_LEVEL_SETS
            for (rid, lv) in pairs
                def = AgentRuleLint.RULE_DEFS_BY_ID[rid]
                @test def.default_level == lv
                @test AgentRuleLint.rule_def_preset_name(def) == name
            end
        end
    end

    @testset "preset alone enables rule at frozen default" begin
        pol = _load_cfg(_pinned_minimal("presets = [\"shell-safety\"]\n"))
        @test pol.shell_safety.active
        want = AgentRuleLint.preset_frozen_default_level(
            "shell-safety",
            AgentRuleLint.SHELL_SAFETY_PRESET_ID,
        )
        @test pol.shell_safety.level == want
        reg = AgentRuleLint.build_builtin_registry(pol)
        @test haskey(reg, AgentRuleLint.SHELL_SAFETY_PRESET_ID)
    end

    @testset "[rules.<id>] overrides preset default level" begin
        pol = _load_cfg(
            _pinned_minimal(
                """
                presets = [\"shell-safety\"]
                [rules.\"shell-safety/process-pattern\"]
                level = \"warn\"
                """,
            ),
        )
        @test pol.shell_safety.active
        @test pol.shell_safety.level == AgentRuleLint.Level.WARN
        reg = AgentRuleLint.build_builtin_registry(pol)
        @test reg[AgentRuleLint.SHELL_SAFETY_PRESET_ID].level == AgentRuleLint.Level.WARN
    end

    @testset "repo dogfood preset unsafe-boundary/strict unchanged" begin
        cfg_path = joinpath(ROOT, AgentRuleLint.CONFIG_FILENAME)
        isfile(cfg_path) || return
        pol = AgentRuleLint.load_policy(ROOT)
        @test "unsafe-boundary/strict" in pol.presets
        @test pol.unsafe_boundary_strict.active
        frozen = AgentRuleLint.preset_frozen_default_level(
            "unsafe-boundary/strict",
            AgentRuleLint.UNSAFE_BOUNDARY_STRICT_PRESET_ID,
        )
        @test pol.unsafe_boundary_strict.level == AgentRuleLint.Level.WARN
        @test frozen == AgentRuleLint.Level.WARN
    end
end
