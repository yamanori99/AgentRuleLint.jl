@testset "diff symlinks (#305)" begin
    function _symlink_hits(res)
        return filter(
            d -> d.rule_id == AgentRuleLint.ANALYSIS_INCOMPLETE_RULE && !d.suppressed,
            res.violations,
        )
    end

    @testset "retarget does not lint through link" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_project_cfg())
            write(joinpath(dir, "t1.jl"), "ok\n")
            write(joinpath(dir, "t2.jl"), "ok\nx = \"FORBIDDEN_DIFF_TOKEN\"\n")
            symlink("t1.jl", joinpath(dir, "lnk.jl"))
            git_commit_all!(dir, "base")
            rm(joinpath(dir, "lnk.jl"))
            symlink("t2.jl", joinpath(dir, "lnk.jl"))
            git_commit_all!(dir, "retarget")
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
            hits = _symlink_hits(res)
            @test length(hits) == 1
            @test first(hits).path == "lnk.jl"
            @test first(hits).span.start_line == 1
            lit = filter(
                d -> d.rule_id == "project/diff-literal" && !d.suppressed,
                res.violations,
            )
            @test isempty(lit)
            @test res.exit_code == 1
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "typechange regular file to symlink" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_project_cfg())
            write(joinpath(dir, "was_file.jl"), "x = \"FORBIDDEN_DIFF_TOKEN\"\n")
            git_commit_all!(dir, "base")
            rm(joinpath(dir, "was_file.jl"))
            write(joinpath(dir, "t.jl"), "ok\n")
            symlink("t.jl", joinpath(dir, "was_file.jl"))
            git_commit_all!(dir, "typechange")
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
            hits = _symlink_hits(res)
            @test any(d -> d.path == "was_file.jl", hits)
            lit = filter(
                d -> d.rule_id == "project/diff-literal" && !d.suppressed,
                res.violations,
            )
            @test isempty(lit)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "added symlink to target outside repository" begin
        dir = abspath(mktempdir())
        outside = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_project_cfg())
            git_commit_all!(dir, "base")
            write(joinpath(outside, "out.jl"), "ok\nx = \"FORBIDDEN_DIFF_TOKEN\"\n")
            symlink(joinpath(outside, "out.jl"), joinpath(dir, "linked.jl"))
            git_commit_all!(dir, "add symlink")
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
            hits = _symlink_hits(res)
            @test length(hits) == 1
            @test first(hits).path == "linked.jl"
            lit = filter(
                d -> d.rule_id == "project/diff-literal" && !d.suppressed,
                res.violations,
            )
            @test isempty(lit)
        finally
            rm(dir, recursive = true, force = true)
            rm(outside, recursive = true, force = true)
        end
    end

    @testset "plain check still follows symlinks (regression)" begin
        dir = abspath(mktempdir())
        outside = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_project_cfg())
            write(joinpath(outside, "out.jl"), "x = \"FORBIDDEN_DIFF_TOKEN\"\n")
            symlink(joinpath(outside, "out.jl"), joinpath(dir, "linked.jl"))
            git_commit_all!(dir, "base")
            res = AgentRuleLint.check(dir)
            lit = filter(
                d ->
                    d.rule_id == "project/diff-literal" &&
                        d.path == "linked.jl" &&
                        !d.suppressed,
                res.violations,
            )
            @test length(lit) == 1
        finally
            rm(dir, recursive = true, force = true)
            rm(outside, recursive = true, force = true)
        end
    end
end