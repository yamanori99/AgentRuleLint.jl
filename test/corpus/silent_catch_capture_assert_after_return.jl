function capture_assert_after_unreachable_return()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return
    return @test err isa ErrorException
end
