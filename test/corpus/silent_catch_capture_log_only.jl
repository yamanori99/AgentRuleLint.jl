function capture_then_log()
    err = nothing
    try
        risky()
    catch e
        err = e
    end
    @info "captured" exception = err
end
