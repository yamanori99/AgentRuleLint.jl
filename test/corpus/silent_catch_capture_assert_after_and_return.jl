function capture_assert_after_and_return()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    isempty(ARGS) && return
    return @test err isa ErrorException
end
