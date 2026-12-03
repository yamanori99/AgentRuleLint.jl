"""Fill intent/do_not/fix from `RuleDef` for built-in rules (config cannot override)."""
function fill_builtin_docs!(spec::RuleSpec)
    def = get(RULE_DEFS_BY_ID, spec.id, nothing)
    def === nothing && return spec
    intent = def.intent
    do_not = def.do_not
    fix = isempty(spec.fix) ? def.fix : spec.fix
    return RuleSpec(spec.id, spec.origin, spec.level, intent, do_not, fix, spec.extra)
end

"""Attach built-in explain text that lives with the rule definition."""
function builtin_explain_extras(id::AbstractString)
    id == ANALYSIS_INCOMPLETE_RULE && return analysis_incomplete_explain_extra()
    id == WORKTREE_SYMLINK_RULE && return worktree_symlink_explain_extra()
    id == EXPECT_AUDIT_ID && return expect_audit_explain_extra()
    id == "unsafe-boundary" && return unsafe_boundary_explain_extra()
    id == UNSAFE_BOUNDARY_STRICT_PRESET_ID && return unsafe_boundary_strict_explain_extra()
    id == SHELL_SAFETY_PRESET_ID && return shell_safety_explain_extra()
    id == SILENT_CATCH_ID && return silent_catch_explain_extra()
    id == MANIFEST_SYNC_RULE && return manifest_sync_explain_extra()
    id == MOVED_DEFINITION_RULE && return moved_definition_explain_extra()
    id == SCOPE_PATHS_RULE && return scope_paths_explain_extra()
    id == PROTECTED_PATHS_RULE && return protected_paths_explain_extra()
    id == TEST_INTEGRITY_RULE && return test_integrity_explain_extra()
    id == TEST_INTEGRITY_SKIP_REASON_RULE && return test_integrity_skip_reason_explain_extra()
    return Dict{Symbol, String}()
end

function attach_rule_explain_docs(spec::RuleSpec)
    extras = builtin_explain_extras(spec.id)
    isempty(extras) && return spec
    extra = copy(spec.extra)
    for (k, v) in extras
        haskey(extra, k) || (extra[k] = v)
    end
    return RuleSpec(spec.id, spec.origin, spec.level, spec.intent, spec.do_not, spec.fix, extra)
end

function _register_builtin!(rules::Dict{String, RuleSpec}, r::RuleSpec)
    rules[r.id] = attach_rule_explain_docs(fill_builtin_docs!(r))
    return nothing
end

"""
    build_builtin_registry(policy) -> Dict{String, RuleSpec}

Fresh built-in rule table for one `check` or `explain` call (reentrant; no global state).
"""
function build_builtin_registry(policy::PolicyBundle)
    rules = Dict{String, RuleSpec}()
    for (_, r) in policy.rules
        _register_builtin!(rules, r)
    end
    if policy.shell_safety.active
        spec = get(policy.rules, SHELL_SAFETY_PRESET_ID, rule_def_to_spec(SHELL_SAFETY_RULE_DEF))
        _register_builtin!(rules, spec)
    end
    if policy.unsafe_boundary.active && get(policy.rules, "unsafe-boundary", nothing) === nothing
        _register_builtin!(rules, rule_def_to_spec(UNSAFE_BOUNDARY_RULE_DEF))
    end
    if policy.unsafe_boundary_strict.active
        spec = get(
            policy.rules,
            UNSAFE_BOUNDARY_STRICT_PRESET_ID,
            rule_def_to_spec(UNSAFE_BOUNDARY_STRICT_RULE_DEF),
        )
        _register_builtin!(rules, spec)
    end
    if policy.moved_definition.active
        spec = get(policy.rules, MOVED_DEFINITION_RULE, rule_def_to_spec(MOVED_DEFINITION_RULE_DEF))
        _register_builtin!(rules, spec)
    end
    if get(policy.rules, EXPECT_AUDIT_ID, nothing) === nothing
        _register_builtin!(rules, rule_def_to_spec(EXPECT_AUDIT_RULE_DEF))
    end
    if get(policy.rules, SILENT_CATCH_ID, nothing) === nothing
        _register_builtin!(rules, rule_def_to_spec(SILENT_CATCH_RULE_DEF))
    end
    if get(policy.rules, MANIFEST_SYNC_RULE, nothing) === nothing
        _register_builtin!(rules, rule_def_to_spec(MANIFEST_SYNC_RULE_DEF))
    end
    if get(policy.rules, SCOPE_PATHS_RULE, nothing) === nothing
        _register_builtin!(rules, rule_def_to_spec(SCOPE_PATHS_RULE_DEF))
    end
    if get(policy.rules, PROTECTED_PATHS_RULE, nothing) === nothing
        _register_builtin!(rules, rule_def_to_spec(PROTECTED_PATHS_RULE_DEF))
    end
    if get(policy.rules, WORKTREE_SYMLINK_RULE, nothing) === nothing
        _register_builtin!(rules, rule_def_to_spec(WORKTREE_SYMLINK_RULE_DEF))
    end
    if get(policy.rules, ANALYSIS_INCOMPLETE_RULE, nothing) === nothing
        _register_builtin!(rules, rule_def_to_spec(ANALYSIS_INCOMPLETE_RULE_DEF))
    end
    return rules
end
