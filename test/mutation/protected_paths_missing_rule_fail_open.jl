include("mutation_lib.jl")

run_source_mutation(;
    name = "protected-paths missing rule fail-open",
    rel_path = "src/rules/protected_paths.jl",
    needle = """
    function enforce_protected_paths(root::AbstractString, base::AbstractString, policy::PolicyBundle)
        _protected_paths_spec(policy)
        events = git_diff_path_events(root, base)
    """,
    replacement = """
    function enforce_protected_paths(root::AbstractString, base::AbstractString, policy::PolicyBundle)
        get(policy.rules, PROTECTED_PATHS_RULE, nothing) === nothing && return Violation[]
        events = git_diff_path_events(root, base)
    """,
    verify = root -> begin
        script = """
        using AgentRuleLint
        const _ROOT = $(repr(MUTATION_ROOT))
        base = AgentRuleLint.resolve_policy(_ROOT)
        policy = AgentRuleLint.PolicyBundle(
            base.agentrulelint_version,
            base.default_format,
            base.exit_severity,
            base.exit_severity_source,
            base.max_hits_per_rule,
            base.presets,
            Dict{String, AgentRuleLint.RuleSpec}(),
            base.project_rules,
            base.on_allow_rule,
            base.shell_safety,
            base.unsafe_boundary,
            base.unsafe_boundary_strict,
            base.moved_definition,
            base.config_path,
            base.config_source,
            base.project_toml_policy,
            base.protected_path_globs,
        )
        try
            AgentRuleLint.enforce_protected_paths(_ROOT, \"HEAD^1\", policy)
            exit($(_MUTATION_VERIFY_DETECTED_EXIT))
        catch err
            err isa AgentRuleLint.InternalError ? exit(0) : rethrow(err)
        end
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
