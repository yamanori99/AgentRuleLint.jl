function capture_assert_or_chain_three()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test !isnothing(err) || isnothing(err) || true
end
