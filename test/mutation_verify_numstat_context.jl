using Test, AgentRuleLint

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

dir = mktempdir()
try
    _materialize_fixture_repo(dir)
    try
        AgentRuleLint.git_diff_changed_lines(dir, "HEAD^1", "expect.jl")
        exit(0)
    catch err
        err isa AgentRuleLint.GitError || rethrow(err)
        occursin("disagree with numstat", err.msg) || rethrow(err)
        occursin("path=expect.jl", err.msg) || rethrow(err)
        exit(42)
    end
finally
    rm(dir, recursive = true, force = true)
end
