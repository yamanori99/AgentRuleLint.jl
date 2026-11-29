include("mutation_lib.jl")

run_source_mutation(;
    name = "moved-definition preset enables without rules table",
    rel_path = "src/rules/moved_definition.jl",
    needle = """
    function enforce_moved_definitions(
            root::AbstractString,
            base::AbstractString,
            policy::PolicyBundle,
            syntax_version::VersionNumber,
        )
        cfg = policy.moved_definition""",
    replacement = """
    function enforce_moved_definitions(
            root::AbstractString,
            base::AbstractString,
            policy::PolicyBundle,
            syntax_version::VersionNumber,
        )
        get(policy.rules, MOVED_DEFINITION_RULE, nothing) === nothing && return Violation[]
        cfg = policy.moved_definition""",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation/detectors/moved_definition_preset_only.jl")
        return detector_disabled(cmd; dir = root)
    end,
)
