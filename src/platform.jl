# Supported host OS for repository inspection (0.1.0: macOS and Linux only; full Windows in #99).

"""True when repository inspection must fail closed on this host (`windows === Sys.iswindows()` only)."""
function platform_unsupported(windows::Bool)::Bool
    return windows
end

function unsupported_platform_error_message()::String
    return "unsupported platform: Windows (AgentRuleLint 0.1.0 supports macOS and Linux only; see https://github.com/yamanori99/AgentRuleLint.jl/issues/99)"
end

"""Throw `ConfigError` (exit 2) on unsupported hosts before any repository file is read."""
function require_supported_platform!()
    platform_unsupported(Sys.iswindows()) || return nothing
    throw(ConfigError(unsupported_platform_error_message()))
end
