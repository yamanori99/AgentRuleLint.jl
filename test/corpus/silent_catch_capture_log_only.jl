function capture_then_log()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    return @info "captured" exception = err
end
