using AgentRuleLint

include(joinpath(@__DIR__, "git_test_helpers.jl"))

dir = mktempdir()
try
    AgentRuleLint.git_run_scope() do
        init_git_repo!(dir)
    end
    proc = Threads.@spawn begin
        local d = $dir
        out = String(
            AgentRuleLint.read_git_cmd(
                d,
                "rev-parse",
                "--is-inside-work-tree";
                error_prefix = "fresh-task git",
            ),
        )
        return strip(out) == "true"
    end
    ok = try
        fetch(proc)
    catch err
        err isa InterruptException && rethrow()
        if err isa TaskFailedException
            ex = err.task.exception
            ex isa AgentRuleLint.InternalError && exit(42)
        end
        err isa AgentRuleLint.InternalError && exit(42)
        rethrow()
    end
    ok || exit(42)
    exit(0)
finally
    rm(dir, recursive = true, force = true)
end
