const _REMOVED_DEFAULT_FORMAT_MSG =
    "default_format was removed from .AgentRuleLint.jl.toml (use agentrulelint check --format human|json)"
const _REMOVED_MAX_HITS_MSG =
    "max_hits_per_rule was removed from .AgentRuleLint.jl.toml (not supported)"

@testset "removed presentation config keys" begin
    function minimal_config(extra::AbstractString = "")
        v = agentrulelint_version_pin()
        return """
        agentrulelint_version = \"$(v)\"
        $extra
        """
    end

    function config_msg(extra::AbstractString)
        ver = agentrulelint_version_pin()
        body = "agentrulelint_version = \"$(ver)\"\n" * extra
        raw = AgentRuleLint.load_toml_string(body, "fixture")
        try
            AgentRuleLint.policy_from_dict(raw, joinpath(ROOT, ".AgentRuleLint.jl.toml"))
            return nothing
        catch err
            err isa AgentRuleLint.ConfigError && return err.msg
            rethrow()
        end
    end

    @test config_msg("default_format = \"json\"\n") == _REMOVED_DEFAULT_FORMAT_MSG
    @test config_msg("default_format = \"agent\"\n") == _REMOVED_DEFAULT_FORMAT_MSG
    @test config_msg("max_hits_per_rule = 20\n") == _REMOVED_MAX_HITS_MSG
    @test config_msg("max_hits_per_rule = \"twenty\"\n") == _REMOVED_MAX_HITS_MSG

    @testset "check exits 2 when config has removed keys" begin
        for extra in ("default_format = \"human\"\n", "max_hits_per_rule = 3\n")
            root = mktempdir()
            try
                write(
                    joinpath(root, ".AgentRuleLint.jl.toml"),
                    minimal_config(extra),
                )
                write(joinpath(root, "sample.jl"), "x = 1\n")
                cd(root) do
                    @test AgentRuleLint.cli_main(["check", "sample.jl"]) == 2
                end
            finally
                rm(root, recursive = true, force = true)
            end
        end
    end
end
