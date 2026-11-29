function capture_assert_isa()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test err isa ErrorException
end

function capture_assert_not_nothing()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test err !== nothing
end

function capture_assert_showerror()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test occursin("message", sprint(showerror, err))
end
