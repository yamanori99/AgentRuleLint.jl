using AgentRuleLint

include(joinpath(@__DIR__, "git_test_helpers.jl"))

const ROOT = normpath(joinpath(@__DIR__, ".."))
const _RAT_TWO = "v = 1\n@test v == 1\nw = 2\n@test w == 2\n"
const _HIDE_BAD = "v = 1\n@test v == 1\n>>>>\nw = 2\n@test w == 2\n"
cfg = read(joinpath(ROOT, ".AgentRuleLint.jl.toml"), String)
AgentRuleLint.git_run_scope() do
    dir = abspath(mktempdir())
    try
        init_git_repo!(dir)
        write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
        mkpath(joinpath(dir, "test"))
        write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
        write(joinpath(dir, "test", "case.jl"), _RAT_TWO)
        git_commit_all!(dir, "base")
        write(joinpath(dir, "test", "case.jl"), _HIDE_BAD)
        git_commit_all!(dir, "head syntax hides assertion")
        res, contexts = AgentRuleLint.run_check_pipeline(dir; diff_base = "HEAD^1")
        incomplete = filter(d -> d.rule_id == "analysis-incomplete" && !d.suppressed, res.violations)
        ratchet = filter(
            d -> d.rule_id == "test-integrity" && occursin("assertion count decreased", d.message),
            res.violations,
        )
        parse_fail = any(fc -> fc.parse_error !== nothing, contexts)
        silent_pass = isempty(incomplete) && isempty(ratchet) && !parse_fail
        exit(silent_pass ? 42 : 0)
    finally
        rm(dir, recursive = true, force = true)
    end
end
