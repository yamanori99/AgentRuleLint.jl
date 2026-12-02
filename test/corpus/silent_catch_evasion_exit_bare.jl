function swallow_exit_bare()
    return try
        risky()
    catch err
        err isa InterruptException && rethrow()
        exit()
    end
end
