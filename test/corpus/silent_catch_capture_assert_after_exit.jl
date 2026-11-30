function capture_assert_after_exit()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    exit(0)
    @test err isa ErrorException
end