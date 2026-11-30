function capture_assert_test_broken_kw()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test err isa ErrorException broken = true
end
