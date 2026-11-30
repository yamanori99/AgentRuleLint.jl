function capture_assert_inside_quote()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    q = quote
        err = e
        @test err isa ErrorException
    end
    return q
end
