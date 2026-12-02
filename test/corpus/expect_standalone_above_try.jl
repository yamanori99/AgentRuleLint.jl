# Standalone expect line directly above `try` (regression: UTF-8 line indexing, #273).
# agentrulelint-expect: silent-catch reason="fixture for standalone expect above try"
try
    1 + 1
catch err
    err isa InterruptException && rethrow()
    rethrow()
end
