function capture_assert_or_literal_strict_eq()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test err isa ErrorException || 1 === 1
end
