using AgentRuleLint

function _hunk_cross_check_detected()::Bool
    body = "@@ -10,3 +10,1 @@\n+a\n"
    try
        AgentRuleLint._changed_lines_from_diff_output(body, "", "target.jl")
        return false
    catch err
        err isa InterruptException && rethrow()
        if err isa AgentRuleLint.GitError
            return occursin("disagree with diff content", err.msg) &&
                occursin("path=target.jl", err.msg)
        end
        rethrow()
    end
end

exit(_hunk_cross_check_detected() ? 42 : 0)
