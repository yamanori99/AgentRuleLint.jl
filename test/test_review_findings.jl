@testset "review findings" begin

    function protected_cfg(extra = "")
        ver = agentrulelint_version_pin()
        return """
        agentrulelint_version = \"$(ver)\"

        [rules.protected-paths]
        level = \"forbid\"
        paths = [
          { glob = "docs/**", reason = "docs require review" },
        ]
        $extra
        """
    end

    function init_protected_hit_repo()
        dir = abspath(mktempdir())
        init_git_repo!(dir)
        write(joinpath(dir, ".AgentRuleLint.jl.toml"), protected_cfg())
        mkpath(joinpath(dir, "docs"))
        write(joinpath(dir, "docs", "owned.txt"), "v1\n")
        git_commit_all!(dir, "base")
        write(joinpath(dir, "docs", "owned.txt"), "v2\n")
        git_commit_all!(dir, "change")
        return dir
    end

    function protected_hits(res)
        return filter(
            d -> d.rule_id == "protected-paths" && AgentRuleLint.is_violation_hit(d),
            res.violations,
        )
    end

    @testset "protected change default exit 1" begin
        dir = init_protected_hit_repo()
        try
            cd(dir) do
                r = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                @test r.exit_code == 1
                @test !r.approval_by_review
                hits = protected_hits(r)
                @test length(hits) == 1
                @test first(hits).disposition == AgentRuleLint.FindingDisposition.NEEDS_HUMAN_APPROVAL
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "with option exit 0 and review section" begin
        dir = init_protected_hit_repo()
        try
            cd(dir) do
                r = AgentRuleLint.check(dir; diff_base = "HEAD^1", approval_by_review = true)
                @test r.exit_code == 0
                @test r.violation_count == 0
                text = AgentRuleLint.format_human(
                    r;
                    root = dir,
                    io = IOContext(IOBuffer(), :color => false),
                )
                @test occursin("Needs owner approval", text)
                hits = protected_hits(r)
                @test all(
                    d -> d.disposition == AgentRuleLint.FindingDisposition.NEEDS_HUMAN_APPROVAL,
                    hits,
                )
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "protected plus must-fix still exit 1 with option" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            cfg = protected_cfg() * """

                [[project_rules]]
                id = "lit"
                level = "deny"
                paths = ["**"]
                forbid_literals = ["BADTOKEN"]
                intent = ""
                do_not = ""
                """
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "docs"))
            write(joinpath(dir, "docs", "owned.txt"), "v1\n")
            write(joinpath(dir, "src.jl"), "x = 1\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "docs", "owned.txt"), "v2\n")
            write(joinpath(dir, "src.jl"), "x = \"BADTOKEN\"\n")
            git_commit_all!(dir, "change")
            cd(dir) do
                r = AgentRuleLint.check(dir; diff_base = "HEAD^1", approval_by_review = true)
                @test r.exit_code == 1
                @test r.violation_count == 1
                must_fix = AgentRuleLint.must_fix_active_violations(r.violations)
                @test length(must_fix) == 1
                @test first(must_fix).rule_id == "project/lit"
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "analysis-incomplete still fails with option" begin
        rel = "test/corpus/test_integrity_fold_budget.jl"
        r = AgentRuleLint.check(ROOT; paths = [rel], approval_by_review = true)
        @test r.exit_code == 1
        inc = filter(
            d -> d.rule_id == "analysis-incomplete" && AgentRuleLint.is_violation_hit(d),
            r.violations,
        )
        @test !isempty(inc)
        @test all(d -> d.disposition == AgentRuleLint.FindingDisposition.MUST_FIX, inc)
    end

    @testset "config cannot enable approval_by_review" begin
        dir = abspath(mktempdir())
        try
            ver = agentrulelint_version_pin()
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                """
                agentrulelint_version = \"$(ver)\"
                approval_by_review = true

                [rules.protected-paths]
                level = \"forbid\"
                """,
            )
            cd(dir) do
                @test AgentRuleLint.cli_main(["check"]) == 2
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "malformed CLI value exit 2" begin
        @test AgentRuleLint.cli_main(["check", "--approval-by-review=false"]) == 2
    end
end
