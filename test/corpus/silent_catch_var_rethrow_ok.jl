function ok_var_rethrow(e)
    return try
        risky()
    catch e
        var"rethrow"()
    end
end

function ok_or_var_rethrow(e)
    return try
        risky()
    catch e
        e isa ErrorException || var"rethrow"()
    end
end

function ok_var_throw(e)
    return try
        risky()
    catch e
        var"throw"(e)
    end
end

function ok_quote_rethrow()
    return try
        risky()
    catch e
        Base.:rethrow()
    end
end
