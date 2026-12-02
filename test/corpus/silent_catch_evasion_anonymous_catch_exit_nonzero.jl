function anonymous_exit_nonzero()
    return try
        risky()
    catch
        exit(1)
    end
end
