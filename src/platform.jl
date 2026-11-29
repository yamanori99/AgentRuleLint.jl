# Supported host OS for repository inspection (0.1.0: macOS and Linux only; full Windows in #99).

const _TLS_PLATFORM_WINDOWS_OVERRIDE = :agentrulelint_platform_windows_override

"""Task-local Windows simulation for tests (`true` / `false`); not set means `Sys.iswindows()`."""
function _platform_is_windows()::Bool
    tls = task_local_storage()
    if haskey(tls, _TLS_PLATFORM_WINDOWS_OVERRIDE)
        return tls[_TLS_PLATFORM_WINDOWS_OVERRIDE]::Bool
    end
    return Sys.iswindows()
end

"""True when `check` and repo-inspecting CLI commands must fail closed (default: Windows)."""
function platform_unsupported(win::Bool = _platform_is_windows())::Bool
    return win
end

function _unsupported_platform_error_message()::String
    return "unsupported platform: Windows (AgentRuleLint 0.1.0 supports macOS and Linux only; see https://github.com/yamanori99/AgentRuleLint.jl/issues/99)"
end

"""Throw `ConfigError` (exit 2) on unsupported hosts before any repository file is read."""
function require_supported_platform!()
    platform_unsupported() || return nothing
    throw(ConfigError(_unsupported_platform_error_message()))
    return nothing
end