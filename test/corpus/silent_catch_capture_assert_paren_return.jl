function capture_assert_after_paren_return()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    (return)
    return @test err isa ErrorException
end
