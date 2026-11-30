function capture_assert_after_begin_return()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    begin
        return
    end
    return @test err isa ErrorException
end
