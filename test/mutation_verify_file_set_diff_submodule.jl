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
        AgentRuleLint.run_git_cmd(dir, "-c", "commit.gpgsign=false", "commit", "-q", "-m", "sub A"; cwd = dir)
        mkpath(joinpath(dir, "vendor"))
        write(joinpath(dir, "vendor", "inner.jl"), "x = 1\n")
        AgentRuleLint.run_git_cmd(
            dir,
            "update-index",
            "--cacheinfo",
            "160000",
            "fedcba9876543210fedcba9876543210fedcba98",
            "vendor";
            cwd = dir,
        )
        AgentRuleLint.run_git_cmd(dir, "-c", "commit.gpgsign=false", "commit", "-q", "-m", "sub B"; cwd = dir)
        ok = false
        try
            AgentRuleLint.check(dir; diff_base = "HEAD^1")
        catch err
            err isa InterruptException && rethrow()
            if err isa AgentRuleLint.SourceError &&
                    occursin("vendor", sprint(showerror, err))
                ok = true
            else
                rethrow()
            end
        end
        exit(ok ? 0 : 42)
    finally
        rm(dir, recursive = true, force = true)
    end
end
