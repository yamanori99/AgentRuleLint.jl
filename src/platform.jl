# Supported host OS for repository inspection (main: macOS and Linux only; full Windows in #99).
# On the windows-support branch, require_supported_platform! is a no-op; restore the throw before merging to main.

"""True when repository inspection must fail closed on this host (`windows === Sys.iswindows()` only)."""
function platform_unsupported(windows::Bool)::Bool
    return windows
end

function unsupported_platform_error_message()::String
    return "unsupported platform: Windows (AgentRuleLint 0.1.0 supports macOS and Linux only; see https://github.com/yamanori99/AgentRuleLint.jl/issues/99)"
end

"""Throw `ConfigError` (exit 2) on unsupported hosts before any repository file is read (main only; no-op on windows-support)."""
function require_supported_platform!()
    return nothing
end
