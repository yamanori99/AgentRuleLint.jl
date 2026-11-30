using AgentRuleLint

include(joinpath(@__DIR__, "git_test_helpers.jl"))

const ROOT = normpath(joinpath(@__DIR__, ".."))
cfg = read(joinpath(ROOT, ".AgentRuleLint.jl.toml"), String)
AgentRuleLint.git_run_scope() do
    dir = abspath(mktempdir())
    try
        init_git_repo!(dir)
        write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
        mkpath(joinpath(dir, "test"))
        write(joinpath(dir, "test", "test_b.jl"), "@test true\n")
        write(
            joinpath(dir, "test", "runtests.jl"),
            "# line 1 touch\ninclude(joinpath(@__DIR__, \"test_b.jl\"))\n",
        )
        git_commit_all!(dir, "base")
        write(joinpath(dir, "test", "runtests.jl"), "# line 1 touch\n")
        git_commit_all!(dir, "drop joinpath include")
        res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
        ok = any(
            d ->
                d.rule_id == "test-integrity" &&
                    occursin("removed from test/runtests.jl", d.message) &&
                    occursin("joinpath", d.message),
            res.violations,
        )
        exit(ok ? 0 : 2)
    finally
        rm(dir, recursive = true, force = true)
    end
end