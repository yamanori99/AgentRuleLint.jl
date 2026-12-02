function probe_asserted_isa_alive()
    alive = try
        risky()
        true
    catch err
        err isa ErrorException
    end
    return @test alive
end
