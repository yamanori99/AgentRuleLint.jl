using AgentRuleLint

include(joinpath(@__DIR__, "git_test_helpers.jl"))

AgentRuleLint.git_run_scope() do
    dir = abspath(mktempdir())
    try
        init_git_repo!(dir)
        write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_project_cfg())
        write(joinpath(dir, ".gitignore"), "ignored.jl\n")
        write(joinpath(dir, "base.jl"), "x = 1\n")
        git_commit_all!(dir, "base")
        write(joinpath(dir, "ignored.jl"), "x = \"FORBIDDEN_DIFF_TOKEN\"\n")
        res = AgentRuleLint.check(dir)
        ok = !any(d -> endswith(d.rule_id, "diff-literal") && d.path == "ignored.jl", res.violations)
        exit(ok ? 0 : 42)
    finally
        rm(dir, recursive = true, force = true)
    end
end
