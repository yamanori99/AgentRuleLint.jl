function capture_then_begin_rebind()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    begin
        err = nothing
    end
    return @test err !== nothing
end
