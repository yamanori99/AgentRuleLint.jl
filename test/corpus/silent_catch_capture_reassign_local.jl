function capture_then_local_rebind()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    local err = nothing
    return @test err !== nothing
end
