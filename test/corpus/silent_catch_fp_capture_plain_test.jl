function capture_plain_test_stmt()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    @test err isa ErrorException
    return nothing
end
