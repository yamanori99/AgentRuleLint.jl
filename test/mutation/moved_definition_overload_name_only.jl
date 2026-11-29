include("mutation_lib.jl")

run_source_mutation(;
    name = "moved-definition overload diff uses fingerprint",
    rel_path = "src/rules/moved_definition.jl",
    needle = "h.name == d.name && definition_fingerprint(h) == fp && return true",
    replacement = "h.name == d.name && return true",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation/detectors/moved_definition_overload_move.jl")
        return detector_disabled(cmd; dir = root)
    end,
)
