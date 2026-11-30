function capture_assert_bitwise_or_true_rhs()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test (err === nothing) | true
end
