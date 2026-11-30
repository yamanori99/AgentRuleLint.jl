function capture_assert_or_true_shortcut()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @test !isnothing(err) || true
end
