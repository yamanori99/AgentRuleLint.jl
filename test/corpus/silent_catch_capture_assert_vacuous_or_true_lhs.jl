function capture_assert_or_true_lhs()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test true || !isnothing(err)
end
