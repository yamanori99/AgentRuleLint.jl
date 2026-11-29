@testset "test-integrity default levels (#180 step 5)" begin
    @testset "built-in inject when config omits test-integrity table" begin
        dir = abspath(mktempdir())
        try
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                """
                agentrulelint_version = \"0.1\"

                [rules.protected-paths]
                level = \"forbid\"
                """,
            )
            pol = AgentRuleLint.load_policy(dir)
            spec = get(pol.rules, "test-integrity", nothing)
            @test spec !== nothing
            @test spec.level == AgentRuleLint.Level.DENY
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "forbid detection stays forbid when rule level is warn" begin
        dir = abspath(mktempdir())
        try
            mkpath(joinpath(dir, "test"))
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                """
                agentrulelint_version = \"0.1\"

                [rules.test-integrity]
                level = \"warn\"
                """,
            )
            write(joinpath(dir, "test", "case.jl"), "@test true\n")
            res = AgentRuleLint.check(dir; paths = [joinpath("test", "case.jl")])
            hits = filter(
                d -> d.rule_id == "test-integrity" && occursin("trivially true", d.message),
                res.violations,
            )
            @test length(hits) == 1
            @test hits[1].level == AgentRuleLint.Level.FORBID
            @test AgentRuleLint.check_exit_code(res.violations, AgentRuleLint.Level.DENY) != 0
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "deny detection downgrades with rule warn; deny row suppressible" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                """
                agentrulelint_version = \"0.1\"

                [rules.test-integrity]
                level = \"deny\"
                """,
            )
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
            write(joinpath(dir, "test", "case.jl"), "@test 1 == 1\n")
            git_commit_all!(dir, "base")
            expect_hdr = string("# ", "agentrulelint-expect", ": test-integrity reason=\"known platform flake\"")
            write(
                joinpath(dir, "test", "case.jl"),
                string(expect_hdr, "\n@test_skip false\n"),
            )
            git_commit_all!(dir, "skip")
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
            hits = filter(
                d -> d.rule_id == "test-integrity" && occursin("test_skip count increased", d.message),
                res.violations,
            )
            @test length(hits) == 1
            @test hits[1].level == AgentRuleLint.Level.DENY
            @test hits[1].suppressed
            active = filter(d -> !d.suppressed, res.violations)
            @test AgentRuleLint.check_exit_code(active, AgentRuleLint.Level.DENY) == 0
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "heuristic rows off unless rule level is forbid (opt-in)" begin
        dir = abspath(mktempdir())
        try
            mkpath(joinpath(dir, "test"))
            cp(
                joinpath(ROOT, "test", "corpus", "test_integrity_broad_throws.jl"),
                joinpath(dir, "test", "broad.jl"),
            )
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                """
                agentrulelint_version = \"0.1\"

                [rules.test-integrity]
                level = \"deny\"
                """,
            )
            res_deny = AgentRuleLint.check(dir; paths = [joinpath("test", "broad.jl")])
            @test isempty(filter(d -> d.rule_id == "test-integrity", res_deny.violations))

            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                """
                agentrulelint_version = \"0.1\"

                [rules.test-integrity]
                level = \"forbid\"
                """,
            )
            res_forbid = AgentRuleLint.check(dir; paths = [joinpath("test", "broad.jl")])
            h = filter(d -> d.rule_id == "test-integrity", res_forbid.violations)
            @test !isempty(h)
            @test all(d -> d.level == AgentRuleLint.Level.DENY, h)
        finally
            rm(dir, recursive = true, force = true)
        end
    end
end
