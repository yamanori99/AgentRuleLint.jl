function capture_assert_shadow_comprehension()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test [err for err in (1,)] == [1]
end
