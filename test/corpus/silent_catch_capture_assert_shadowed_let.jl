function capture_assert_on_shadowed_let()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test let err = 1
        err == 1
    end
end
