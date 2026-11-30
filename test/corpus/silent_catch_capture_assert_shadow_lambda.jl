function capture_assert_shadow_lambda_param()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test (err -> true)(1)
end
