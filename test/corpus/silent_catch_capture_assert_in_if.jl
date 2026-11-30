function capture_assert_inside_if()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return if err !== nothing
        @test err isa ErrorException
    end
end
