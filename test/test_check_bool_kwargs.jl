@testset "check boolean keywords fail closed" begin
    _INVALID_BOOL_KWS = ("yes", 1, 0, nothing, missing)

    function assert_bool_kw_config_error(err)
        @test err isa AgentRuleLint.ConfigError
        @test occursin("must be true or false", sprint(showerror, err))
        @test AgentRuleLint.exit_code_for_error(err) == 2
        return nothing
    end

    @testset "approval_by_review" begin
        root = mktempdir()
        try
            for raw in _INVALID_BOOL_KWS
                err = try
                    AgentRuleLint.check(root; approval_by_review = raw)
                    nothing
                catch e
                    e
                end
                @test err !== nothing
                @test occursin("approval_by_review", sprint(showerror, err))
                assert_bool_kw_config_error(err)
            end
            @test AgentRuleLint.check(ROOT; approval_by_review = true).exit_code isa Int
            @test AgentRuleLint.check(ROOT; approval_by_review = false).exit_code isa Int
        finally
            rm(root, recursive = true, force = true)
        end
        @test AgentRuleLint.cli_main(["check", "--approval-by-review=false"]) == 2
    end

    @testset "worktree_config" begin
        root = mktempdir()
        try
            for raw in _INVALID_BOOL_KWS
                err = try
                    AgentRuleLint.check(root; worktree_config = raw)
                    nothing
                catch e
                    e
                end
                @test err !== nothing
                @test occursin("worktree_config", sprint(showerror, err))
                assert_bool_kw_config_error(err)
            end
        finally
            rm(root, recursive = true, force = true)
        end
        cd(ROOT) do
            @test AgentRuleLint.cli_main(["check", "--worktree-config=1"]) == 2
        end
    end
end
