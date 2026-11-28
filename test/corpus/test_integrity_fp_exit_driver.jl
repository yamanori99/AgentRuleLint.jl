# Legitimate patterns for files reachable from test/runtests.jl (driver scope).

# exit inside a helper that the driver never calls.
function emergency_abort()
    return exit(1)
end

# User-defined exit is not a process exit call at the call site semantics we care about.
struct SuiteRunner end
exit(::SuiteRunner) = nothing
@test SuiteRunner() isa SuiteRunner

# Macro bodies are not walked for direct exit calls in the driver.
macro maybe_exit(ex)
    return quote
        $(esc(ex))
    end
end

# Base.exit mention in a string is not an exit call.
const DRIVER_HINT = "do not call Base.exit() from runtests"
@test occursin("exit", DRIVER_HINT)

# Nested function inside a module is not driver-top-level exit.
module SuiteGuards
    function bail(code)
        return code != 0 && exit(code)
    end
end
