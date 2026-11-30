using AgentRuleLint

include(joinpath(@__DIR__, "git_test_helpers.jl"))

const _FIXTURE = normpath(joinpath(@__DIR__, "fixtures", "diff_numstat_context"))

dir = abspath(mktempdir())
try
    init_git_repo!(dir)
    write(joinpath(dir, "expect.jl"), read(joinpath(_FIXTURE, "expect_base.snapshot"), String))
    git_commit_all!(dir, "base")
    write(joinpath(dir, "expect.jl"), read(joinpath(_FIXTURE, "expect_head.snapshot"), String))
    git_commit_all!(dir, "head")
    lines = try
        AgentRuleLint.build_diff_scope(dir, "HEAD^1")
        AgentRuleLint.git_diff_changed_lines(dir, "HEAD^1", "expect.jl")
    catch
        Set{Int}()
    end
    ok = !isempty(lines)
    exit(ok ? 0 : 42)
finally
    rm(dir, recursive = true, force = true)
end
