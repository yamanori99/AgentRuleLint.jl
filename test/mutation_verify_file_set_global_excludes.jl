using AgentRuleLint

include(joinpath(@__DIR__, "git_test_helpers.jl"))

AgentRuleLint.git_run_scope() do
    dir = abspath(mktempdir())
    home = abspath(mktempdir())
    try
        init_git_repo!(dir)
        write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_project_cfg())
        write(joinpath(dir, "base.jl"), "x = 1\n")
        git_commit_all!(dir, "base")
        write(joinpath(dir, "bare.jl"), "x = \"FORBIDDEN_DIFF_TOKEN\"\n")
        excl = joinpath(home, "global-excludes")
        write(excl, "*.jl\n")
        write(joinpath(home, ".gitconfig"), "[core]\n\texcludesFile = $excl\n")
        ok = withenv("HOME" => home, "GIT_CONFIG_GLOBAL" => nothing) do
            res = AgentRuleLint.check(dir)
            any(d -> endswith(d.rule_id, "diff-literal") && d.path == "bare.jl", res.violations)
        end
        exit(ok ? 0 : 42)
    finally
        rm(home, recursive = true, force = true)
        rm(dir, recursive = true, force = true)
    end
end
