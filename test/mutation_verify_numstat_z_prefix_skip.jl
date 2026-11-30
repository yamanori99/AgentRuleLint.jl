using AgentRuleLint

function _prefix_skip_introduces_decoy_key()::Bool
    decoy = "1\t2\tother.jl"
    payload = "108\t14\ttarget.jl\0diff --git a/x b/y\n+line\n\0" * decoy
    try
        m = AgentRuleLint._parse_numstat_z_by_path(payload)
        return haskey(m, "other.jl")
    catch err
        err isa InterruptException && rethrow()
        err isa AgentRuleLint.GitError && return false
        rethrow()
    end
end

exit(_prefix_skip_introduces_decoy_key() ? 42 : 0)
