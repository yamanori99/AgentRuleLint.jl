err = nothing
try
    risky()
catch e
    err = e
end
@test err isa ErrorException
