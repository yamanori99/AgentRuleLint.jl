using AgentRuleLint

if isdefined(AgentRuleLint, :git_worker_bootstrap!)
    AgentRuleLint.git_worker_bootstrap!()
end
path = AgentRuleLint._process_empty_global_config_path()
fh = open(path, "r+")
try
    write(fh, "x")
    flush(fh)
    try
        AgentRuleLint._git_global_config_path()
        exit(42)
    catch err
        err isa InterruptException && rethrow()
        err isa AgentRuleLint.InternalError && exit(0)
        rethrow(err)
    end
finally
    close(fh)
    open(path, "w") do io
    end
end
