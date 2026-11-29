function capture_assert_on_field_name()
    other = (err = nothing,)
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test other.err === nothing
end
