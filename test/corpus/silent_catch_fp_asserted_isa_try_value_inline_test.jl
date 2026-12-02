function probe_asserted_isa_inline()
    return @test try
        risky()
        true
    catch err
        err isa ErrorException
    end
end
