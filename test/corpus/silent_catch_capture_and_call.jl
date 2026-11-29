function capture_catch_also_calls()
    err = nothing
    try
        risky()
    catch e
        err = e
        println(e)
    end
    return @test err isa ErrorException
end
