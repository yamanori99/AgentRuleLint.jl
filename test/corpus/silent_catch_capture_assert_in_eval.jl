function capture_assert_inside_eval()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    @eval @test err isa ErrorException
    return nothing
end
