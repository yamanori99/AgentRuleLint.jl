function capture_try_value_isa()
    err = try
        risky()
        nothing
    catch e
        e
    end
    return @test err isa ErrorException
end

function capture_try_value_not_nothing()
    err = try
        risky()
        nothing
    catch e
        e
    end
    return @test err !== nothing
end

function capture_try_value_showerror()
    err = try
        risky()
        nothing
    catch e
        e
    end
    return @test occursin("message", sprint(showerror, err))
end
