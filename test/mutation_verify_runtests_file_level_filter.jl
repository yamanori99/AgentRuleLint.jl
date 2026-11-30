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
        write(joinpath(dir, "test", "test_a.jl"), "@test true\n")
        write(
            joinpath(dir, "test", "runtests.jl"),
            "# stable driver line\ninclude(\"test_a.jl\")\n",
        )
        git_commit_all!(dir, "base")
        write(joinpath(dir, "test", "runtests.jl"), "# stable driver line\n")
        git_commit_all!(dir, "drop include")
        res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
        ok = any(
            d ->
                d.rule_id == "test-integrity" && occursin(
                    "removed from test/runtests.jl: include(test_a.jl)",
                    d.message,
                ),
            res.violations,
        )
        exit(ok ? 0 : 2)
    finally
        rm(dir, recursive = true, force = true)
    end
end