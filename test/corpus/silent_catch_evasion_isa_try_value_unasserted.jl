function probe_git_error_alive(err)
    return try
        risky()
        true
    catch err
        err isa ErrorException
    end
end
