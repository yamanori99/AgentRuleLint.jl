function capture_qualified_test_macro()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return Test.@test err isa ErrorException
end
