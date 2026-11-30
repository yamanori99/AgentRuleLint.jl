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
            @test occursin("files: $(res.files_tracked_checked) tracked, $(res.files_untracked_checked) untracked", human)
            json = AgentRuleLint.format_json(res)
            summary_line = last(split(strip(json), '\n'; keepempty = false))
            summary = JSON.parse(summary_line)
            @test summary["type"] == "summary"
            @test summary["files_tracked"] == res.files_tracked_checked
            @test summary["files_untracked"] == res.files_untracked_checked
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
            @test res.files_tracked_checked > 0
            if isempty(AgentRuleLint.git_untracked_not_ignored_files(ROOT))
                @test res.files_untracked_checked == 0
            end
        end
    end
end
