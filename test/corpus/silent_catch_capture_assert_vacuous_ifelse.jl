function capture_assert_ifelse_literal_true()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test ifelse(true, true, err)
end
