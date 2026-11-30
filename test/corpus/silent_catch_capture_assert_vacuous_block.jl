function capture_assert_semicolon_true()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test (err; true)
end
