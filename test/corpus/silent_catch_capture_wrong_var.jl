function capture_assert_on_other_var()
    err = nothing
    other = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test other isa ErrorException
end
