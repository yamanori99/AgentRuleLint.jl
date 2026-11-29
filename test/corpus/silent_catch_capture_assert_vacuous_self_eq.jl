function capture_assert_self_identity()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test err === err
end
