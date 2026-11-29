# Legitimate patterns for files reachable from test/runtests.jl (driver scope).

# exit inside a helper that the driver never calls.
function emergency_abort()
    return exit(1)
end

# User-defined exit is not a process exit call at the call site semantics we care about.
struct SuiteRunner end
exit(::SuiteRunner) = nothing
@test SuiteRunner() isa SuiteRunner

# Base.exit mention in a string is not an exit call.
const DRIVER_HINT = "do not call Base.exit() from runtests"
@test occursin("exit", DRIVER_HINT)

# Qualified call name still ends with exit; only direct driver execution is in scope for the suite.
f() = 1
@test f() == 1
