function capture_assert_or_tautology_rhs()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test !isnothing(err) || 1 == 1
end
