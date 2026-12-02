function swallow_exit_bare()
    try
        risky()
    catch err
        err isa InterruptException && rethrow()
        exit()
    end
end
