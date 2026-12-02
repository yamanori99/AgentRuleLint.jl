function pass_interrupt_only(err)
    return try
        risky()
    catch err
        err isa InterruptException && rethrow()
    end
end
