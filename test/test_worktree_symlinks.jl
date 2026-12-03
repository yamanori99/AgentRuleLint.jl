@testset "worktree symlinks (#305)" begin
    rule_id = AgentRuleLint.WORKTREE_SYMLINK_RULE

    function _symlink_hits(res)
        return filter(d -> d.rule_id == rule_id && !d.suppressed, res.violations)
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
            @test first(hits).disposition == AgentRuleLint.FindingDisposition.NEEDS_HUMAN_APPROVAL
            @test first(hits).level == AgentRuleLint.Level.DENY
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
            @test res.exit_code == 1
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
            @test res.exit_code == 1
        finally
            rm(dir, recursive = true, force = true)
            rm(outside, recursive = true, force = true)
        end
    end

    @testset "approval by review defers exit but lists finding" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_project_cfg())
            git_commit_all!(dir, "base")
            write(joinpath(dir, "t.jl"), "ok\n")
            symlink("t.jl", joinpath(dir, "lnk.jl"))
            git_commit_all!(dir, "add link")
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1", approval_by_review = true)
            hits = _symlink_hits(res)
            @test length(hits) == 1
            @test res.exit_code == 0
            @test res.violation_count == 0
            @test res.approval_by_review
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "invalid runtests symlink completes diff check" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_project_cfg())
            mkpath(joinpath(dir, "test"))
            write(
                joinpath(dir, "test", "runtests.jl"),
                "using Test\n@test true\n",
            )
            git_commit_all!(dir, "base")
            rm(joinpath(dir, "test", "runtests.jl"))
            symlink("[", joinpath(dir, "test", "runtests.jl"))
            git_commit_all!(dir, "symlink runtests")
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
            hits = _symlink_hits(res)
            @test any(d -> d.path == "test/runtests.jl", hits)
            @test res.exit_code == 1
            res_app = AgentRuleLint.check(dir; diff_base = "HEAD^1", approval_by_review = true)
            @test any(d -> d.path == "test/runtests.jl", _symlink_hits(res_app))
            @test res_app.exit_code == 0
            @test res_app.violation_count == 0
            @test res_app.approval_by_review
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "invalid src symlink skips content rules in diff" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            cfg = minimal_project_cfg()
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "src"))
            write(joinpath(dir, "src", "widget.jl"), "module Widget\nend\n")
            git_commit_all!(dir, "base")
            rm(joinpath(dir, "src", "widget.jl"))
            symlink("[", joinpath(dir, "src", "widget.jl"))
            git_commit_all!(dir, "symlink src")
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
            hits = _symlink_hits(res)
            @test any(d -> d.path == "src/widget.jl", hits)
            unsafe = filter(
                d -> d.rule_id in ("unsafe-boundary", "project/diff-literal") && !d.suppressed,
                res.violations,
            )
            @test isempty(unsafe)
            @test res.exit_code == 1
            res_app = AgentRuleLint.check(dir; diff_base = "HEAD^1", approval_by_review = true)
            @test any(d -> d.path == "src/widget.jl", _symlink_hits(res_app))
            @test res_app.exit_code == 0
            @test res_app.violation_count == 0
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "plain check reports outside symlink (#339)" begin
        dir = abspath(mktempdir())
        outside = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_project_cfg())
            write(joinpath(outside, "out.jl"), "x = \"FORBIDDEN_DIFF_TOKEN\"\n")
            symlink(joinpath(outside, "out.jl"), joinpath(dir, "linked.jl"))
            git_commit_all!(dir, "base")
            res = AgentRuleLint.check(dir)
            @test length(_symlink_hits(res)) == 1
            lit = filter(
                d ->
                d.rule_id == "project/diff-literal" &&
                    d.path == "linked.jl" &&
                    !d.suppressed,
                res.violations,
            )
            @test isempty(lit)
        finally
            rm(dir, recursive = true, force = true)
            rm(outside, recursive = true, force = true)
        end
    end

    @testset "symlinked nested Project.toml under diff: protected-paths without abort" begin
        dir = abspath(mktempdir())
        outside = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_project_cfg())
            nested = joinpath(dir, "ws", "nested")
            mkpath(nested)
            write(
                joinpath(nested, "Project.toml"),
                "name = \"Pkg\"\nuuid = \"00000000-0000-0000-0000-000000000002\"\n",
            )
            git_commit_all!(dir, "base")
            rm(joinpath(dir, "ws"), recursive = true)
            mkpath(joinpath(outside, "nested"))
            write(
                joinpath(outside, "nested", "Project.toml"),
                "name = \"Pkg\"\nuuid = \"00000000-0000-0000-0000-000000000002\"\n\n[deps]\nExample = \"7876f07c-e8a1-12d4-82e0-7e9bfbbff5b7\"\n",
            )
            symlink(outside, joinpath(dir, "ws"))
            run_git_cmd(dir, "add", "-A"; cwd = dir)
            git_commit_all!(dir, "nested project symlink")
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
            prot = filter(
                d -> d.rule_id == "protected-paths" && !d.suppressed,
                res.violations,
            )
            @test any(d -> d.path == "ws/nested/Project.toml", prot)
            @test all(
                d -> d.disposition == AgentRuleLint.FindingDisposition.NEEDS_HUMAN_APPROVAL,
                prot,
            )
            @test res.exit_code == 1
        finally
            rm(dir, recursive = true, force = true)
            rm(outside, recursive = true, force = true)
        end
    end
end
