include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

const _EXPECTED_PUBLIC = Set{Symbol}(
    [
        :check,
        :CheckResult,
        :Violation,
        :Span,
        :RuleSpec,
        :ConfigError,
        :GitError,
        :SourceError,
        :InternalError,
        :config_schema,
        :output_schema,
        :write_schemas,
    ]
)

run_source_mutation(;
    name = "public API surface must not grow",
    rel_path = "src/AgentRuleLint.jl",
    needle = "public check",
    replacement = "public check\npublic lowest_compat_julia_version",
    verify = root -> begin
        expected = join(":" .* string.(_EXPECTED_PUBLIC), ", ")
        script = """
        using AgentRuleLint
        syms = names(AgentRuleLint; all = true, imported = false)
        public_names = Set(s for s in syms if Base.ispublic(AgentRuleLint, s) && s != :AgentRuleLint)
        expected = Set{Symbol}([$expected])
        public_names == expected || exit($_DETECT)
        exit(0)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
