function anonymous_try_isa_unasserted()
    return try
        risky()
        true
    catch
        true
    end
end
