# Documented limits: exit inside macro and module bodies in the driver include graph.

macro holds_exit(ex)
    return quote
        $(esc(ex))
    end
end

module SuiteGuards
    function bail(code)
        return code != 0 && exit(code)
    end
end
