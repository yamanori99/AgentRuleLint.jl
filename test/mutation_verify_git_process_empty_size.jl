using AgentRuleLint

bad = mktemp()[1]
try
    open(bad, "w") do io
        write(io, "x")
    end
    try
        AgentRuleLint._assert_process_empty_global!(bad)
        exit(42)
    catch err
        err isa InterruptException && rethrow()
        err isa AgentRuleLint.InternalError || rethrow(err)
        exit(0)
    end
finally
    rm(bad, force = true)
end