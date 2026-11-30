function capture_assert_test_skip_kw()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test err isa ErrorException skip = true
end
