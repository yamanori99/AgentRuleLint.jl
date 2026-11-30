# Issue #283 step 1: missing `level` uses RuleDef.default_level; expect-audit injects when table omitted.

using AgentRuleLint
using Test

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

@testset "config rule default levels (#283 step 1)" begin
    @testset "missing level in [rules.<id>] uses RuleDef.default_level" begin
        def = AgentRuleLint.RULE_DEFS_BY_ID["silent-catch"].default_level
        pol = _load_cfg(_pinned_minimal("[rules.silent-catch]\n"))
        spec = get(pol.rules, "silent-catch", nothing)
        @test spec !== nothing
        @test spec.level == def
        @test spec.level == AgentRuleLint.Level.WARN
    end

    @testset "hand-written config without [rules.expect-audit] keeps rule active at forbid" begin
        pol = _load_cfg(
            _pinned_minimal(
                """
                [rules.protected-paths]
                level = \"forbid\"
                """,
            ),
        )
        spec = get(pol.rules, "expect-audit", nothing)
        @test spec !== nothing
        @test spec.level == AgentRuleLint.Level.FORBID
        @test AgentRuleLint.is_forbid_rule(pol, "expect-audit")
    end

    @testset "missing level forbidden when RuleDef default is allow" begin
        body = _pinned_minimal("[rules.\"test-integrity-skip-reason\"]\n")
        err = try
            _load_cfg(body)
            nothing
        catch e
            e
        end
        @test err isa AgentRuleLint.ConfigError
        @test occursin("must be set explicitly", sprint(showerror, err))
        @test occursin("default to allow", sprint(showerror, err))
    end

    @testset "missing level forbidden on [rules.test-integrity] table" begin
        body = _pinned_minimal("[rules.test-integrity]\n")
        err = try
            _load_cfg(body)
            nothing
        catch e
            e
        end
        @test err isa AgentRuleLint.ConfigError
        @test occursin("must be set explicitly", sprint(showerror, err))
        @test occursin("vary by detection row", sprint(showerror, err))
    end

    @testset "test-integrity omit table still injects deny" begin
        pol = _load_cfg(_pinned_minimal("[rules.protected-paths]\nlevel = \"forbid\"\n"))
        spec = get(pol.rules, "test-integrity", nothing)
        @test spec !== nothing
        @test spec.level == AgentRuleLint.Level.DENY
    end

    @testset "expect-audit level below forbid is ConfigError" begin
        for lv in ("deny", "warn", "allow")
            body = _pinned_minimal("[rules.expect-audit]\nlevel = \"$lv\"\n")
            err = try
                _load_cfg(body)
                nothing
            catch e
                e
            end
            @test err isa AgentRuleLint.ConfigError
            @test occursin("must be forbid", sprint(showerror, err))
        end
    end
end
