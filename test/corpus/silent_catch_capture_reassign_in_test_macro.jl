function capture_assign_inside_test_macro()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test (err = nothing) === nothing
end
