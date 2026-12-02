function evasion_return_false_in_catch()
    return try
        risky()
        true
    catch err
        return false
    end
end
