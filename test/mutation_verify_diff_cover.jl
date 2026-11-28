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
        write(joinpath(dir, "test", "runtests.jl"), "include(\"all.jl\")\n")
        write(joinpath(dir, "test", "all.jl"), "x = length([1])\n@test x == 1\n")
        git_commit_all!(dir, "base")
        write(joinpath(dir, "test", "a.jl"), "# stripped\n")
        write(joinpath(dir, "test", "b.jl"), "# stripped\n")
        write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\ninclude(\"b.jl\")\n")
        rm(joinpath(dir, "test", "all.jl"))
        git_commit_all!(dir, "split bad")
        res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
        ok = any(d -> occursin("removed from test/runtests.jl: include(all.jl)", d.message), res.violations)
        exit(ok ? 0 : 2)
    finally
        rm(dir, recursive = true, force = true)
    end
end
