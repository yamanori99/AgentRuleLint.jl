using AgentRuleLint

include(joinpath(@__DIR__, "git_test_helpers.jl"))

AgentRuleLint.git_run_scope() do
    dir = abspath(mktempdir())
    try
        init_git_repo!(dir)
        write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_project_cfg())
        write(joinpath(dir, "ok.jl"), "x = 1\n")
        git_commit_all!(dir, "base")
        AgentRuleLint.run_git_cmd(
            dir,
            "update-index",
            "--add",
            "--cacheinfo",
            "160000",
            "0123456789abcdef0123456789abcdef01234567",
            "vendor";
            cwd = dir,
        )
        res = AgentRuleLint.check(dir)
        ok = res.files_skipped_not_in_worktree >= 1
        exit(ok ? 0 : 42)
    finally
        rm(dir, recursive = true, force = true)
    end
end
