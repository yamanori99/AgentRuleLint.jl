using AgentRuleLint
using JSON
using JSONSchema
using Test

include(joinpath(@__DIR__, "git_test_helpers.jl"))

function _literal_cfg()
    return minimal_project_cfg()
end

function _has_literal_hit(res::AgentRuleLint.CheckResult, path::AbstractString)
    p = AgentRuleLint.normalize_path(String(path))
    return any(
        d -> startswith(d.rule_id, "project/") && endswith(d.rule_id, "diff-literal") && d.path == p,
        res.violations,
    )
end

@testset "lint file set (#158)" begin
    @testset "plain check: untracked not-ignored is checked" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _literal_cfg())
            write(joinpath(dir, "tracked.jl"), "x = 1\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "scratch.jl"), "x = \"FORBIDDEN_DIFF_TOKEN\"\n")
            res = AgentRuleLint.check(dir)
            @test _has_literal_hit(res, "scratch.jl")
            @test res.files_untracked_checked >= 1
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "plain check: ignored file is not checked" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _literal_cfg())
            write(joinpath(dir, ".gitignore"), "ignored.jl\n")
            write(joinpath(dir, "tracked.jl"), "x = 1\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "ignored.jl"), "x = \"FORBIDDEN_DIFF_TOKEN\"\n")
            res = AgentRuleLint.check(dir)
            @test !_has_literal_hit(res, "ignored.jl")
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "plain check: tracked path matching gitignore is still checked" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _literal_cfg())
            write(joinpath(dir, ".gitignore"), "keepme.jl\n")
            write(joinpath(dir, "keepme.jl"), "x = \"FORBIDDEN_DIFF_TOKEN\"\n")
            run_git_cmd(dir, "add", "-f", "keepme.jl"; cwd = dir)
            git_commit_all!(dir, "base")
            res = AgentRuleLint.check(dir)
            @test _has_literal_hit(res, "keepme.jl")
            @test res.files_tracked_checked >= 1
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "--diff: untracked file is added" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _literal_cfg())
            write(joinpath(dir, "base.jl"), "x = 1\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "new.jl"), "x = \"FORBIDDEN_DIFF_TOKEN\"\n")
            res = AgentRuleLint.check(dir; diff_base = "HEAD")
            @test _has_literal_hit(res, "new.jl")
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "--diff: submodule gitlink bump fails closed (#306)" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _literal_cfg())
            write(joinpath(dir, "ok.jl"), "x = 1\n")
            git_commit_all!(dir, "base")
            run_git_cmd(
                dir,
                "update-index",
                "--add",
                "--cacheinfo",
                "160000",
                "0123456789abcdef0123456789abcdef01234567",
                "vendor";
                cwd = dir,
            )
            run_git_cmd(dir, "-c", "commit.gpgsign=false", "commit", "-q", "-m", "sub A"; cwd = dir)
            mkpath(joinpath(dir, "vendor"))
            write(joinpath(dir, "vendor", "inner.jl"), "x = 1\n")
            run_git_cmd(
                dir,
                "update-index",
                "--cacheinfo",
                "160000",
                "fedcba9876543210fedcba9876543210fedcba98",
                "vendor";
                cwd = dir,
            )
            run_git_cmd(dir, "-c", "commit.gpgsign=false", "commit", "-q", "-m", "sub B"; cwd = dir)
            entries = AgentRuleLint.git_diff_name_status(dir, "HEAD^1")
            @test ('M', "vendor") in entries
            @test_throws AgentRuleLint.SourceError r"vendor" AgentRuleLint.check(
                dir;
                diff_base = "HEAD^1",
            )
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "hostile global excludesFile does not change plain check" begin
        dir = abspath(mktempdir())
        home = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _literal_cfg())
            write(joinpath(dir, "base.jl"), "x = 1\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "bare.jl"), "x = \"FORBIDDEN_DIFF_TOKEN\"\n")
            excl = joinpath(home, "global-excludes")
            write(excl, "*.jl\n")
            global_cfg = joinpath(home, ".gitconfig")
            write(global_cfg, "[core]\n\texcludesFile = $excl\n")
            res_clean = AgentRuleLint.check(dir)
            res_hostile = withenv("HOME" => home, "GIT_CONFIG_GLOBAL" => nothing) do
                AgentRuleLint.check(dir)
            end
            @test _has_literal_hit(res_clean, "bare.jl")
            @test _has_literal_hit(res_hostile, "bare.jl")
            @test res_clean.files_untracked_checked == res_hostile.files_untracked_checked
        finally
            rm(home, recursive = true, force = true)
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "not a git repository: fail closed" begin
        dir = abspath(mktempdir())
        try
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _literal_cfg())
            write(joinpath(dir, "walkme.jl"), "x = \"FORBIDDEN_DIFF_TOKEN\"\n")
            @test_throws AgentRuleLint.GitError AgentRuleLint.check(dir)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "file-set counts in human and json" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _literal_cfg())
            write(joinpath(dir, "a.jl"), "x = 1\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "u.jl"), "y = 2\n")
            res = AgentRuleLint.check(dir)
            human = AgentRuleLint.format_human(res; root = dir)
            @test occursin(
                "files: $(res.files_tracked_checked) tracked, $(res.files_untracked_checked) untracked, $(res.files_skipped_not_in_worktree) skipped (not in worktree)",
                human,
            )
            json = AgentRuleLint.format_json(res)
            summary_line = last(split(strip(json), '\n'; keepempty = false))
            summary = JSON.parse(summary_line)
            @test summary["type"] == "summary"
            @test summary["files_tracked"] == res.files_tracked_checked
            @test summary["files_untracked"] == res.files_untracked_checked
            @test summary["files_skipped_not_in_worktree"] == res.files_skipped_not_in_worktree
            full = AgentRuleLint.output_schema()
            line_validator = Schema(
                Dict(
                    "\$defs" => full["\$defs"],
                    "oneOf" => full["items"]["oneOf"],
                ),
            )
            for line in split(strip(json), '\n'; keepempty = false)
                rec = JSON.parse(line; dicttype = Dict{String, Any})
                @test validate(line_validator, rec) === nothing
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "dogfood checkout: counts match git file set" begin
        AgentRuleLint.git_run_scope() do
            policy, _ = AgentRuleLint.resolve_check_policy(ROOT)
            rx = AgentRuleLint.project_rule_path_regexes(policy)
            set = AgentRuleLint.discover_lint_file_set(ROOT; paths = String[], diff_base = nothing, project_regexes = rx)
            res = AgentRuleLint.check(ROOT)
            @test res.files_tracked_checked == set.tracked_count
            @test res.files_untracked_checked == set.untracked_count
            @test res.files_skipped_not_in_worktree == set.skipped_not_in_worktree
            @test res.files_tracked_checked !== nothing && res.files_tracked_checked > 0
            if isempty(AgentRuleLint.git_untracked_not_ignored_files(ROOT))
                @test res.files_untracked_checked == 0
            end
        end
    end

    @testset "explicit paths without git: file counts unknown" begin
        dir = abspath(mktempdir())
        try
            write(joinpath(dir, "only.jl"), "x = 1\n")
            res = AgentRuleLint.check(dir; paths = ["only.jl"])
            @test res.files_tracked_checked === nothing
            @test res.files_untracked_checked === nothing
            human = AgentRuleLint.format_human(res; root = dir)
            @test !occursin("files:", human)
            json = AgentRuleLint.format_json(res)
            summary_line = last(split(strip(json), '\n'; keepempty = false))
            summary = JSON.parse(summary_line)
            @test summary["files_tracked"] === nothing
            @test summary["files_untracked"] === nothing
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "git ls-files without worktree file: skipped from lint set" begin
        @testset "submodule gitlink (mode 160000)" begin
            dir = abspath(mktempdir())
            try
                init_git_repo!(dir)
                write(joinpath(dir, ".AgentRuleLint.jl.toml"), _literal_cfg())
                write(joinpath(dir, "ok.jl"), "x = 1\n")
                git_commit_all!(dir, "base")
                run_git_cmd(
                    dir,
                    "update-index",
                    "--add",
                    "--cacheinfo",
                    "160000",
                    "0123456789abcdef0123456789abcdef01234567",
                    "vendor";
                    cwd = dir,
                )
                policy, _ = AgentRuleLint.resolve_check_policy(dir)
                rx = AgentRuleLint.project_rule_path_regexes(policy)
                set = AgentRuleLint.discover_lint_file_set(dir; project_regexes = rx)
                # Intent: gitlink has no readable file at that path; skip (no crash, no silent lint).
                @test "vendor" ∉ set.paths
                res = AgentRuleLint.check(dir)
                @test res.files_skipped_not_in_worktree == 1
                @test res.exit_code in (0, 1, 2)
            finally
                rm(dir, recursive = true, force = true)
            end
        end

        @testset "tracked file deleted in worktree (unstaged)" begin
            dir = abspath(mktempdir())
            try
                init_git_repo!(dir)
                write(joinpath(dir, ".AgentRuleLint.jl.toml"), _literal_cfg())
                write(joinpath(dir, "gone.jl"), "x = 1\n")
                git_commit_all!(dir, "base")
                rm(joinpath(dir, "gone.jl"))
                policy, _ = AgentRuleLint.resolve_check_policy(dir)
                rx = AgentRuleLint.project_rule_path_regexes(policy)
                set = AgentRuleLint.discover_lint_file_set(dir; project_regexes = rx)
                # Intent: index lists gone.jl; worktree missing -> skip. Main walkdir never listed it.
                @test "gone.jl" ∉ set.paths
                res = AgentRuleLint.check(dir)
                @test res.files_skipped_not_in_worktree == 1
            finally
                rm(dir, recursive = true, force = true)
            end
        end

        @testset "skip-worktree with missing worktree file" begin
            dir = abspath(mktempdir())
            try
                init_git_repo!(dir)
                write(joinpath(dir, ".AgentRuleLint.jl.toml"), _literal_cfg())
                write(joinpath(dir, "skipme.jl"), "x = 1\n")
                git_commit_all!(dir, "base")
                run_git_cmd(dir, "update-index", "--skip-worktree", "skipme.jl"; cwd = dir)
                rm(joinpath(dir, "skipme.jl"))
                policy, _ = AgentRuleLint.resolve_check_policy(dir)
                rx = AgentRuleLint.project_rule_path_regexes(policy)
                set = AgentRuleLint.discover_lint_file_set(dir; project_regexes = rx)
                @test "skipme.jl" ∉ set.paths
            finally
                rm(dir, recursive = true, force = true)
            end
        end

        @testset "sparse checkout: path outside cone missing in worktree" begin
            dir = abspath(mktempdir())
            try
                init_git_repo!(dir)
                write(joinpath(dir, ".AgentRuleLint.jl.toml"), _literal_cfg())
                mkpath(joinpath(dir, "in_cone"))
                mkpath(joinpath(dir, "out_cone"))
                write(joinpath(dir, "in_cone", "hit.jl"), "x = 1\n")
                write(joinpath(dir, "out_cone", "miss.jl"), "x = 1\n")
                git_commit_all!(dir, "base")
                run_git_cmd(dir, "sparse-checkout", "init", "--cone"; cwd = dir)
                run_git_cmd(dir, "sparse-checkout", "set", "in_cone"; cwd = dir)
                policy, _ = AgentRuleLint.resolve_check_policy(dir)
                rx = AgentRuleLint.project_rule_path_regexes(policy)
                set = AgentRuleLint.discover_lint_file_set(dir; project_regexes = rx)
                @test "in_cone/hit.jl" ∈ set.paths
                @test "out_cone/miss.jl" ∉ set.paths
                res = AgentRuleLint.check(dir)
                @test res.files_skipped_not_in_worktree == 1
            finally
                rm(dir, recursive = true, force = true)
            end
        end
    end

    @testset "symlinks vs main walkdir" begin
        @testset "tracked symlink to file outside repo is reported not followed (#339)" begin
            dir = abspath(mktempdir())
            outside = abspath(mktempdir())
            try
                init_git_repo!(dir)
                write(joinpath(dir, ".AgentRuleLint.jl.toml"), _literal_cfg())
                write(joinpath(outside, "out.jl"), "x = \"FORBIDDEN_DIFF_TOKEN\"\n")
                link = joinpath(dir, "linked.jl")
                symlink(joinpath(outside, "out.jl"), link)
                run_git_cmd(dir, "add", "linked.jl"; cwd = dir)
                git_commit_all!(dir, "base")
                res = AgentRuleLint.check(dir)
                @test !_has_literal_hit(res, "linked.jl")
                rule = AgentRuleLint.WORKTREE_SYMLINK_RULE
                @test any(d -> d.rule_id == rule && d.path == "linked.jl" && !d.suppressed, res.violations)
            finally
                rm(dir, recursive = true, force = true)
                rm(outside, recursive = true, force = true)
            end
        end

        @testset "dangling tracked symlink is reported (#339)" begin
            dir = abspath(mktempdir())
            try
                init_git_repo!(dir)
                write(joinpath(dir, ".AgentRuleLint.jl.toml"), _literal_cfg())
                symlink("no-such-target.jl", joinpath(dir, "dangling.jl"))
                run_git_cmd(dir, "add", "dangling.jl"; cwd = dir)
                git_commit_all!(dir, "base")
                res = AgentRuleLint.check(dir)
                rule = AgentRuleLint.WORKTREE_SYMLINK_RULE
                @test any(d -> d.rule_id == rule && d.path == "dangling.jl" && !d.suppressed, res.violations)
                @test res.exit_code == 1
            finally
                rm(dir, recursive = true, force = true)
            end
        end
    end
end
