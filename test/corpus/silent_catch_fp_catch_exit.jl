function mutation_driver_fail_closed()
    try
        risky()
    catch err
        err isa InterruptException && rethrow()
        exit(1)
    end
    return 0
end
