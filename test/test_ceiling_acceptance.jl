@testset "ceiling acceptance (#293)" begin
    function minimal_cfg()
        ver = agentrulelint_version_pin()
        return """
        agentrulelint_version = \"$(ver)\"

        [rules.ceiling-ratchet]
        level = \"forbid\"

        [[project_rules]]
        id = \"ratchet-lit\"
        level = \"deny\"
        paths = [\"hit.jl\"]
        forbid_literals = [\"CEILING_TOKEN\"]
        intent = \"\"
        do_not = \"\"
        """
    end

    function write_ceilings!(dir, body)
        mkpath(joinpath(dir, ".agentrulelint"))
        write(joinpath(dir, ".agentrulelint", "ceilings.toml"), body)
        return nothing
    end

    @testset "adoption flow end to end" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_cfg())
            write(joinpath(dir, "hit.jl"), "x = \"CEILING_TOKEN\"\n")
            prepare_plain_check_root!(dir)
            res0 = AgentRuleLint.check(dir)
            @test res0.exit_code == 1

            cd(dir) do
                @test AgentRuleLint.cli_main(["ratchet", "--write"]) == 0
            end
            res1 = AgentRuleLint.check(dir)
            @test res1.exit_code == 0
            accepted = filter(
                d -> d.disposition == AgentRuleLint.FindingDisposition.ACCEPTED_BY_CEILING,
                res1.violations,
            )
            @test length(accepted) == 1

            write(
                joinpath(dir, "hit.jl"),
                "x = \"CEILING_TOKEN\"\ny = \"CEILING_TOKEN\"\n",
            )
            res2 = AgentRuleLint.check(dir)
            @test res2.exit_code == 1
            ratchet_hits = filter(d -> d.rule_id == "ceiling-ratchet", res2.violations)
            @test any(d -> occursin("violation count increased", d.message), ratchet_hits)

            write(joinpath(dir, "hit.jl"), "x = 1\n")
            res3 = AgentRuleLint.check(dir)
            @test res3.exit_code == 1
            @test any(
                d -> d.rule_id == "ceiling-ratchet" && occursin("violation count decreased", d.message),
                res3.violations,
            )

            cd(dir) do
                @test AgentRuleLint.cli_main(["ratchet", "--write"]) == 0
            end
            res4 = AgentRuleLint.check(dir)
            @test res4.exit_code == 0
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "human output lists accepted findings" begin
        dir = abspath(mktempdir())
        try
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_cfg())
            write(joinpath(dir, "hit.jl"), "x = \"CEILING_TOKEN\"\n")
            write_ceilings!(
                dir,
                """
                [violations."project/ratchet-lit"]
                "hit.jl" = 1
                """,
            )
            prepare_plain_check_root!(dir)
            res = AgentRuleLint.check(dir)
            @test res.exit_code == 0
            human = AgentRuleLint.format_human(res; root = dir, output_width = 240)
            @test occursin("Accepted by ceilings:", human)
            @test occursin("1/1", human)
            @test occursin("accepted 1", lowercase(human))
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff swap fails despite count under ceiling" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_cfg())
            write(joinpath(dir, "hit.jl"), "x = \"CEILING_TOKEN\"\ny = \"CEILING_TOKEN\"\n")
            write_ceilings!(
                dir,
                """
                [violations."project/ratchet-lit"]
                "hit.jl" = 2
                """,
            )
            git_commit_all!(dir, "base")
            write(joinpath(dir, "hit.jl"), "x = 1\ny = \"CEILING_TOKEN\"\nz = \"CEILING_TOKEN\"\n")
            git_commit_all!(dir, "swap")
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
            @test res.exit_code == 1
            swap_hits = filter(
                d -> d.rule_id == "project/ratchet-lit" && d.path == "hit.jl",
                res.violations,
            )
            @test !isempty(swap_hits)
            @test all(
                d -> d.disposition == AgentRuleLint.FindingDisposition.MUST_FIX,
                swap_hits,
            )
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "forbid findings never accepted" begin
        ver = agentrulelint_version_pin()
        cfg = """
        agentrulelint_version = \"$(ver)\"

        [rules.ceiling-ratchet]
        level = \"forbid\"

        [[project_rules]]
        id = \"forbid-lit\"
        level = \"forbid\"
        paths = [\"hit.jl\"]
        forbid_literals = [\"CEILING_TOKEN\"]
        intent = \"\"
        do_not = \"\"
        """
        dir = abspath(mktempdir())
        try
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            write(joinpath(dir, "hit.jl"), "x = \"CEILING_TOKEN\"\n")
            prepare_plain_check_root!(dir)
            res = AgentRuleLint.check(dir)
            @test res.exit_code == 1
            forbid_hits = filter(d -> d.rule_id == "project/forbid-lit", res.violations)
            @test length(forbid_hits) == 1
            @test forbid_hits[1].disposition == AgentRuleLint.FindingDisposition.MUST_FIX
        finally
            rm(dir, recursive = true, force = true)
        end
    end
end
