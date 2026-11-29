function capture_assert_on_kwarg_name()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test isapprox(1.0, 1.0; err = 2.0)
end
