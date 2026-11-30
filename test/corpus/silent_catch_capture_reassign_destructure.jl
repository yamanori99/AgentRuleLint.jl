function capture_then_destructure_rebind()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    err, y = nothing, 1
    return @test err !== nothing
end
