function capture_assert_after_if_return()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    if true
        return
    end
    return @test err isa ErrorException
end
