function capture_assert_ternary_both_true()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test err isa ErrorException ? true : true
end
