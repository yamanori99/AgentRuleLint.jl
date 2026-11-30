using AgentRuleLint

include(joinpath(@__DIR__, "git_test_helpers.jl"))

const _FIXTURE = normpath(joinpath(@__DIR__, "fixtures", "diff_numstat_context"))

function _default_context_u0_alive()::Bool
    dir = abspath(mktempdir())
    return try
        init_git_repo!(dir)
        write(joinpath(dir, "expect.jl"), read(joinpath(_FIXTURE, "expect_base.snapshot"), String))
        git_commit_all!(dir, "base")
        write(joinpath(dir, "expect.jl"), read(joinpath(_FIXTURE, "expect_head.snapshot"), String))
        git_commit_all!(dir, "head")
        try
            AgentRuleLint.build_diff_scope(dir, "HEAD^1")
            lines = AgentRuleLint.git_diff_changed_lines(dir, "HEAD^1", "expect.jl")
            return !isempty(lines)
        catch err
            err isa InterruptException && rethrow()
            err isa AgentRuleLint.GitError && return false
            rethrow()
        end
    finally
        rm(dir, recursive = true, force = true)
    end
end

exit(_default_context_u0_alive() ? 0 : 42)
