using AgentRuleLint

bad = tempname()
touch(bad)
try
    open(bad, "w") do io
        write(io, "x")
    end
    caught = false
    try
        AgentRuleLint._assert_process_empty_global!(bad)
    catch err
        err isa InterruptException && rethrow()
        if err isa AgentRuleLint.InternalError
            caught = true
        else
            rethrow(err)
        end
    end
    caught || exit(42)
    exit(0)
finally
    rm(bad, force = true)
end
