function swallow_exit_var(code)
    return try
        risky()
    catch err
        err isa InterruptException && rethrow()
        exit(code)
    end
end
