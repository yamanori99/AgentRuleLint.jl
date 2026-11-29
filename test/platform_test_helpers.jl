"""Simulate Windows for the current task (`platform.jl` task-local override)."""
function with_simulated_windows(f)
    tls = task_local_storage()
    key = AgentRuleLint._TLS_PLATFORM_WINDOWS_OVERRIDE
    had = haskey(tls, key)
    old = had ? tls[key] : nothing
    tls[key] = true
    try
        return f()
    finally
        if had
            tls[key] = old
        else
            delete!(tls, key)
        end
    end
end

const UNSUPPORTED_PLATFORM_SNIPPETS = (
    "unsupported platform: Windows",
    "macOS and Linux only",
    "issues/99",
)
