using AgentRuleLint

const _NUMSTAT_FIXTURE = joinpath(@__DIR__, "fixtures", "diff_numstat_context")

function _materialize_fixture_repo(dir::AbstractString)
    dir = abspath(String(dir))
    AgentRuleLint.run_git_cmd(dir, "init", "-q", "-b", "main"; cwd = dir)
    AgentRuleLint.run_git_cmd(dir, "config", "user.email", "agentrulelint@test"; cwd = dir)
    AgentRuleLint.run_git_cmd(dir, "config", "user.name", "agentrulelint"; cwd = dir)
    write(joinpath(dir, "expect.jl"), read(joinpath(_NUMSTAT_FIXTURE, "expect_base.jl"), String))
    AgentRuleLint.run_git_cmd(dir, "add", "-A"; cwd = dir)
    AgentRuleLint.run_git_cmd(
        dir,
        "-c",
        "commit.gpgsign=false",
        "commit",
        "-q",
        "-m",
        "base";
        cwd = dir,
    )
    write(joinpath(dir, "expect.jl"), read(joinpath(_NUMSTAT_FIXTURE, "expect_head.jl"), String))
    AgentRuleLint.run_git_cmd(dir, "add", "-A"; cwd = dir)
    AgentRuleLint.run_git_cmd(
        dir,
        "-c",
        "commit.gpgsign=false",
        "commit",
        "-q",
        "-m",
        "head";
        cwd = dir,
    )
    return dir
end

function _numstat_context_mismatch_detected()::Bool
    dir = mktempdir()
    try
        _materialize_fixture_repo(dir)
        AgentRuleLint.git_diff_changed_lines(dir, "HEAD^1", "expect.jl")
        return false
    catch err
        err isa InterruptException && rethrow()
        if err isa AgentRuleLint.GitError
            return occursin("disagree with numstat", err.msg) &&
                occursin("path=expect.jl", err.msg)
        end
        rethrow()
    finally
        rm(dir, recursive = true, force = true)
    end
end

exit(_numstat_context_mismatch_detected() ? 42 : 0)
