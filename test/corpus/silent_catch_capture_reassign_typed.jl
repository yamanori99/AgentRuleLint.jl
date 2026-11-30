function capture_then_typed_rebind()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    err::Any = nothing
    return @test err !== nothing
end
