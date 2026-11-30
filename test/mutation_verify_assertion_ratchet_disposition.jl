using AgentRuleLint

include(joinpath(@__DIR__, "git_test_helpers.jl"))

const ROOT = normpath(joinpath(@__DIR__, ".."))
const _RAT_TWO = "v = 1\n@test v == 1\nw = 2\n@test w == 2\n"
const _RAT_ONE = "v = 1\n@test v == 1\n"
cfg = read(joinpath(ROOT, ".AgentRuleLint.jl.toml"), String)
AgentRuleLint.git_run_scope() do
    dir = abspath(mktempdir())
    try
        init_git_repo!(dir)
        write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
        mkpath(joinpath(dir, "test"))
        write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
        write(joinpath(dir, "test", "case.jl"), _RAT_TWO)
        git_commit = () -> git_commit_all!(dir, "c")
        git_commit()
        write(joinpath(dir, "test", "case.jl"), _RAT_ONE)
        git_commit()
        res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
        bad = any(
            d ->
                d.rule_id == "test-integrity" &&
                    occursin("assertion count decreased", d.message) &&
                    d.disposition == AgentRuleLint.FindingDisposition.MUST_FIX,
            res.violations,
        )
        exit(bad ? 42 : 0)
    finally
        rm(dir, recursive = true, force = true)
    end
end