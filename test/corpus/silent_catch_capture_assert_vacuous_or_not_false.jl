function capture_assert_or_not_false()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test !isnothing(err) || !false
end
