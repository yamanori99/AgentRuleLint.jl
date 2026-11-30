@testset "removed agent output format" begin
    cli_want = "output format 'agent' was removed for --format (use human or json)"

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
