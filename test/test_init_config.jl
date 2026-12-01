# Issue #283 step 5: `agentrulelint init` writes only the version pin and commented examples.

using AgentRuleLint
using Test

const INIT_CONFIG_GOLDEN = joinpath(ROOT, "test", "goldens", "init", ".AgentRuleLint.jl.toml")

function _policy_builtin_levels(policy::AgentRuleLint.PolicyBundle)
    out = Dict{String, AgentRuleLint.Level.T}()
    for id in AgentRuleLint.DEFAULT_ACTIVE_BUILTIN_RULE_IDS
        spec = get(policy.rules, id, nothing)
        spec === nothing && throw(ArgumentError("missing built-in rule $id"))
        out[id] = spec.level
    end
    return out
end

function _init_policy_from_rendered()
    init_raw = AgentRuleLint.render_init_config()
    return AgentRuleLint.policy_from_dict(
        AgentRuleLint.load_toml_string(init_raw, AgentRuleLint.CONFIG_FILENAME),
        joinpath(ROOT, AgentRuleLint.CONFIG_FILENAME),
    )
end

@testset "init config template (#283 step 5)" begin
    @testset "golden matches render_init_config" begin
        got = AgentRuleLint.render_init_config()
        want = read(INIT_CONFIG_GOLDEN, String)
        @test got == want
    end

    @testset "no uncommented rule tables or presets" begin
        pin = "$(AgentRuleLint.AGENTRULELINT_VERSION.major).$(AgentRuleLint.AGENTRULELINT_VERSION.minor)"
        want_ver = "agentrulelint_version = \"$pin\""
        for line in split(AgentRuleLint.render_init_config(), '\n')
            s = strip(line)
            isempty(s) && continue
            startswith(s, '#') && continue
            @test s == want_ver
        end
    end

    @testset "init config policy matches no-config defaults" begin
        builtin = AgentRuleLint.default_policy(ROOT)
        init = _init_policy_from_rendered()
        @test _policy_builtin_levels(builtin) == _policy_builtin_levels(init)
    end

    @testset "init refuses to overwrite existing config" begin
        root = mktempdir()
        try
            existing = "agentrulelint_version = \"0.1\"\n"
            write(joinpath(root, AgentRuleLint.CONFIG_FILENAME), existing)
            cd(root) do
                @test AgentRuleLint.cli_main(["init"]) == 2
            end
            @test read(joinpath(root, AgentRuleLint.CONFIG_FILENAME), String) == existing
        finally
            rm(root, recursive = true, force = true)
        end
    end
end
