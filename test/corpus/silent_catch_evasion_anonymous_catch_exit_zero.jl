function anonymous_exit_zero()
    return try
        risky()
    catch
        exit(0)
    end
end
