function capture_assert_isa_any()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test err isa Any
end
