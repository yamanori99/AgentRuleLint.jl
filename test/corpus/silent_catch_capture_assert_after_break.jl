function capture_assert_after_break()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    break
    @test err isa ErrorException
end