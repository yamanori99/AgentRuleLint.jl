function capture_assert_after_continue()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    continue
    @test err isa ErrorException
end