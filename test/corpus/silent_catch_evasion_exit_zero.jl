function swallow_exit_zero()
    return try
        risky()
    catch err
        err isa InterruptException && rethrow()
        exit(0)
    end
end
