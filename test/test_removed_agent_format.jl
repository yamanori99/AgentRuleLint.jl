@testset "removed agent output format" begin
    cfg_agent = "default_format = \"agent\"\n"
    cfg_want =
        "output format 'agent' was removed in .AgentRuleLint.jl.toml as default_format (use human or json)"
    cli_want = "output format 'agent' was removed for --format (use human or json)"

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

    @test config_msg(cfg_agent) == cfg_want

    @testset "CLI --format agent exits 2 with removal message" begin
        cd(ROOT) do
            mktemp() do err_path, _
                code = open(err_path, "w") do err_io
                    redirect_stderr(err_io) do
                        AgentRuleLint.cli_main(["check", "--format", "agent", "test/corpus"])
                    end
                end
                err = read(err_path, String)
                @test code == 2
                @test occursin(cli_want, err)
                @test occursin("AgentRuleLint fail-closed:", err)
            end
            mktemp() do err_path, _
                code = open(err_path, "w") do err_io
                    redirect_stderr(err_io) do
                        AgentRuleLint.cli_main(["check", "--format=agent", "test/corpus"])
                    end
                end
                err = read(err_path, String)
                @test code == 2
                @test occursin(cli_want, err)
            end
        end
    end
end
