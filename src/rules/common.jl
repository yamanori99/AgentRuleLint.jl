# Shared helpers for built-in / preset rule runners.

function _effective_rule_level(policy::PolicyBundle, level::Level.T)
    level == Level.ALLOW && return policy.on_allow_rule
    return level
end

"""Configured enforcement level for a rule id referenced from ceilings.toml."""
function effective_ceiling_rule_level(policy::PolicyBundle, rule_id::String)
    rid = String(rule_id)
    if startswith(rid, "project/")
        pid = rid[(length("project/") + 1):end]
        for pr in policy.project_rules
            pr.id == pid && return _effective_project_level(policy, pr)
        end
        throw(InternalError("internal: unknown project rule id in ceilings: $rid"))
    end
    spec = get(policy.rules, rid, nothing)
    spec === nothing && throw(InternalError("internal: unknown rule id in ceilings: $rid"))
    return _effective_rule_level(policy, spec.level)
end

function _push_builtin_violation!(
        diags::Vector{Violation},
        rule_id::String,
        origin::Origin.T,
        eff_level::Level.T,
        path::String,
        source::AbstractString,
        byte_start::Int,
        byte_end::Int,
        msg::String,
        intent::String,
        do_not::String,
        fix::String = "",
    )
    sp = span_from_byte_range(source, byte_start, byte_end)
    push!(
        diags,
        Violation(
            rule_id,
            origin,
            eff_level,
            path,
            sp,
            sp.start_line,
            "",
            ExpectStatus.NONE,
            false,
            msg,
            intent,
            do_not;
            fix = fix,
        ),
    )
    return nothing
end
