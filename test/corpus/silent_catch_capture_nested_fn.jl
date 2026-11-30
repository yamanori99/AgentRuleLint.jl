function capture_assert_in_nested_fn()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    f = () -> @test err isa ErrorException
    return f
end
