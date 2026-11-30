# `origin/main` @ 6d49ed27: `build_diff_scope` on HEAD^1 raised GitError because default-context
# `--numstat` disagreed with `-U0` hunk totals on the large `src/expect.jl` diff (#252).
# Fixture `test/fixtures/diff_numstat_context` is a minimal expect.jl-shaped repro of that mismatch.

const _FIXTURE = joinpath(@__DIR__, "fixtures", "diff_numstat_context")

@testset "diff regression 6d49ed27 numstat context" begin
    dir = abspath(mktempdir())
    try
        init_git_repo!(dir)
        write(
            joinpath(dir, "expect.jl"),
            read(joinpath(_FIXTURE, "expect_base.snapshot"), String),
        )
        git_commit_all!(dir, "base")
        write(
            joinpath(dir, "expect.jl"),
            read(joinpath(_FIXTURE, "expect_head.snapshot"), String),
        )
        git_commit_all!(dir, "head")
        lines = AgentRuleLint.git_diff_changed_lines(dir, "HEAD^1", "expect.jl")
        @test !isempty(lines)
        scope = AgentRuleLint.build_diff_scope(dir, "HEAD^1")
        scoped = AgentRuleLint.diff_changed_lines(scope, "expect.jl")
        @test scoped == lines
    finally
        rm(dir, recursive = true, force = true)
    end
end
