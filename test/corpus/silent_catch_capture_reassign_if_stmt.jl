function capture_then_if_rebind()
    err = nothing
    c = true
    try
        risky()
    catch e
        err = e
    end
    if c
        err = nothing
    end
    return @test err !== nothing
end
