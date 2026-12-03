# Plain `check` must not dereference worktree symlinks (#339).

include(joinpath(@__DIR__, "git_test_helpers.jl"))

const _FORBIDDEN_PLAIN_SYMLINK_LIT = "PLAIN_SYMLINK_OUTSIDE_LIT"

@testset "plain worktree symlinks (#339)" begin
    rule_id = AgentRuleLint.WORKTREE_SYMLINK_RULE
    lit_id = "project/diff-literal"

    function _literal_cfg()
        ver = agentrulelint_version_pin()
        return """
        agentrulelint_version = \"$ver\"

        [files]
        exclude = [\".AgentRuleLint.jl.toml\"]

        [[project_rules]]
        id = \"diff-literal\"
        level = \"deny\"
        paths = [\"**\"]
        forbid_literals = [\"PLAIN_SYMLINK_OUTSIDE_LIT\"]
        intent = \"\"
        do_not = \"\"
        """
    end

    function _symlink_hits(res)
        return filter(d -> d.rule_id == rule_id && !d.suppressed, res.violations)
    end

    function _literal_at(res, path)
        return any(
            d -> d.rule_id == lit_id && d.path == path && !d.suppressed,
            res.violations,
        )
    end

    @testset "outside target: symlink reported, not linted through" begin
        dir = abspath(mktempdir())
        outside = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _literal_cfg())
            write(joinpath(outside, "out.jl"), "x = \"$(_FORBIDDEN_PLAIN_SYMLINK_LIT)\"\n")
            symlink(joinpath(outside, "out.jl"), joinpath(dir, "linked.jl"))
            run_git_cmd(dir, "add", "linked.jl"; cwd = dir)
            git_commit_all!(dir, "base")
            res = AgentRuleLint.check(dir)
            @test length(_symlink_hits(res)) == 1
            @test first(_symlink_hits(res)).path == "linked.jl"
            @test !_literal_at(res, "linked.jl")
            @test res.exit_code == 1
            res_app = AgentRuleLint.check(dir; approval_by_review = true)
            @test res_app.exit_code == 0
            @test length(_symlink_hits(res_app)) == 1
        finally
            rm(dir, recursive = true, force = true)
            rm(outside, recursive = true, force = true)
        end
    end

    @testset "inside target in file set: lint target once, no symlink finding" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _literal_cfg())
            write(joinpath(dir, "real.jl"), "x = \"$(_FORBIDDEN_PLAIN_SYMLINK_LIT)\"\n")
            symlink("real.jl", joinpath(dir, "linked.jl"))
            run_git_cmd(dir, "add", "real.jl", "linked.jl"; cwd = dir)
            git_commit_all!(dir, "base")
            res = AgentRuleLint.check(dir)
            @test isempty(_symlink_hits(res))
            @test _literal_at(res, "real.jl")
            @test !_literal_at(res, "linked.jl")
            @test res.exit_code == 1
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "paths: symlink to directory outside repo is not walked" begin
        dir = abspath(mktempdir())
        outside = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _literal_cfg())
            deep = joinpath(outside, "deep")
            mkpath(deep)
            write(joinpath(deep, "x.jl"), "x = \"$(_FORBIDDEN_PLAIN_SYMLINK_LIT)\"\n")
            symlink(outside, joinpath(dir, "escape"))
            run_git_cmd(dir, "add", "escape"; cwd = dir)
            git_commit_all!(dir, "base")
            res = AgentRuleLint.check(dir; paths = ["escape"])
            @test !_literal_at(res, "escape/deep/x.jl")
            hits = _symlink_hits(res)
            @test any(d -> d.path == "escape", hits)
            @test res.exit_code == 1
            res_app = AgentRuleLint.check(dir; paths = ["escape"], approval_by_review = true)
            @test res_app.exit_code == 0
        finally
            rm(dir, recursive = true, force = true)
            rm(outside, recursive = true, force = true)
        end
    end

    @testset "directory symlink: no SourceError" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _literal_cfg())
            mkpath(joinpath(dir, "realdir"))
            write(joinpath(dir, "realdir", "innocent.jl"), "x = 1\n")
            symlink("realdir", joinpath(dir, "dir_link"))
            run_git_cmd(dir, "add", "dir_link"; cwd = dir)
            git_commit_all!(dir, "base")
            res = AgentRuleLint.check(dir)
            @test any(d -> d.path == "dir_link", _symlink_hits(res))
            @test res.exit_code == 1
            res_app = AgentRuleLint.check(dir; approval_by_review = true)
            @test res_app.exit_code == 0
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "dangling symlink: reported, exit 1" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _literal_cfg())
            symlink("no-such-target.jl", joinpath(dir, "dangling.jl"))
            run_git_cmd(dir, "add", "dangling.jl"; cwd = dir)
            git_commit_all!(dir, "base")
            res = AgentRuleLint.check(dir)
            @test any(d -> d.path == "dangling.jl", _symlink_hits(res))
            @test res.exit_code == 1
            res_app = AgentRuleLint.check(dir; approval_by_review = true)
            @test res_app.exit_code == 0
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "parent directory symlink: file under path is not read" begin
        dir = abspath(mktempdir())
        outside = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _literal_cfg())
            mkpath(joinpath(dir, "store"))
            write(joinpath(dir, "store", "hit.jl"), "x = \"$(_FORBIDDEN_PLAIN_SYMLINK_LIT)\"\n")
            run_git_cmd(dir, "add", "store/hit.jl"; cwd = dir)
            git_commit_all!(dir, "base")
            rm(joinpath(dir, "store"), recursive = true)
            symlink(outside, joinpath(dir, "store"))
            write(joinpath(outside, "hit.jl"), "x = \"$(_FORBIDDEN_PLAIN_SYMLINK_LIT)\"\n")
            res = AgentRuleLint.check(dir)
            @test !_literal_at(res, "store/hit.jl")
            @test res.exit_code == 1
        finally
            rm(dir, recursive = true, force = true)
            rm(outside, recursive = true, force = true)
        end
    end

    @testset "lexical .. evasion: alias via pivot outside is still reported" begin
        dir = abspath(mktempdir())
        outside = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _literal_cfg())
            write(joinpath(dir, "safe.jl"), "x = \"$(_FORBIDDEN_PLAIN_SYMLINK_LIT)\"\n")
            symlink(outside, joinpath(dir, "pivot"))
            symlink("pivot/../safe.jl", joinpath(dir, "alias.jl"))
            run_git_cmd(dir, "add", "safe.jl", "alias.jl", "pivot"; cwd = dir)
            git_commit_all!(dir, "base")
            res = AgentRuleLint.check(dir)
            @test any(d -> d.path == "alias.jl", _symlink_hits(res))
            @test _literal_at(res, "safe.jl")
            @test !_literal_at(res, "alias.jl")
            @test res.exit_code == 1
        finally
            rm(dir, recursive = true, force = true)
            rm(outside, recursive = true, force = true)
        end
    end

    @testset "symlink Project.toml: plain check completes (manifest-sync skips)" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _literal_cfg())
            write(
                joinpath(dir, "Project.toml"),
                "name = \"Tmp\"\nuuid = \"00000000-0000-0000-0000-000000000001\"\n",
            )
            git_commit_all!(dir, "base")
            rm(joinpath(dir, "Project.toml"))
            symlink("missing-base/Project.toml", joinpath(dir, "Project.toml"))
            run_git_cmd(dir, "add", "Project.toml"; cwd = dir)
            git_commit_all!(dir, "symlink project")
            res = AgentRuleLint.check(dir)
            @test res isa AgentRuleLint.CheckResult
            @test res.exit_code == 1
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "explicit paths: non-Julia files are not parsed" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            ver = agentrulelint_version_pin()
            cfg = """
            agentrulelint_version = \"$ver\"

            [files]
            exclude = [\".AgentRuleLint.jl.toml\"]

            [[project_rules]]
            id = \"diff-literal\"
            level = \"deny\"
            paths = [\"**/*.jl\"]
            forbid_literals = [\"PLAIN_SYMLINK_OUTSIDE_LIT\"]
            intent = \"\"
            do_not = \"\"
            """
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "assets"))
            write(joinpath(dir, "assets", "logo.png"), UInt8[0x89, 0x50, 0x4e, 0x47])
            write(joinpath(dir, "assets", "code.jl"), "x = \"$(_FORBIDDEN_PLAIN_SYMLINK_LIT)\"\n")
            git_commit_all!(dir, "base")
            res = AgentRuleLint.check(dir; paths = ["assets"])
            @test _literal_at(res, "assets/code.jl")
            @test !any(d -> d.path == "assets/logo.png", res.violations)
            @test res.exit_code == 1
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "exclude target: symlink to excluded file is still reported" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            ver = agentrulelint_version_pin()
            cfg = """
            agentrulelint_version = \"$ver\"

            [files]
            exclude = [\"secret.jl\"]

            [[project_rules]]
            id = \"diff-literal\"
            level = \"deny\"
            paths = [\"**\"]
            forbid_literals = [\"PLAIN_SYMLINK_OUTSIDE_LIT\"]
            intent = \"\"
            do_not = \"\"
            """
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            write(joinpath(dir, "secret.jl"), "x = \"$(_FORBIDDEN_PLAIN_SYMLINK_LIT)\"\n")
            symlink("secret.jl", joinpath(dir, "link.jl"))
            run_git_cmd(dir, "add", "secret.jl", "link.jl"; cwd = dir)
            git_commit_all!(dir, "base")
            res = AgentRuleLint.check(dir)
            @test any(d -> d.path == "link.jl", _symlink_hits(res))
            @test !_literal_at(res, "link.jl")
            @test !_literal_at(res, "secret.jl")
            @test res.exit_code == 1
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "symlink loop: reported, no crash" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _literal_cfg())
            symlink("loop_b.jl", joinpath(dir, "loop_a.jl"))
            symlink("loop_a.jl", joinpath(dir, "loop_b.jl"))
            run_git_cmd(dir, "add", "loop_a.jl", "loop_b.jl"; cwd = dir)
            git_commit_all!(dir, "base")
            res = AgentRuleLint.check(dir)
            @test length(_symlink_hits(res)) == 2
            @test res.exit_code == 1
            res_app = AgentRuleLint.check(dir; approval_by_review = true)
            @test res_app.exit_code == 0
        finally
            rm(dir, recursive = true, force = true)
        end
    end
end
