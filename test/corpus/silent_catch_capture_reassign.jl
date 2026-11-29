function capture_reassign_before_assert()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    err = nothing
    @test err === nothing
end
