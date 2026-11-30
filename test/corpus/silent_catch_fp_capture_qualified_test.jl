function capture_qualified_test_macro()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    Test.@test err isa ErrorException
end