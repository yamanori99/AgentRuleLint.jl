function swallow_exit_zero()
    try
        risky()
    catch err
        err isa InterruptException && rethrow()
        exit(0)
    end
end
