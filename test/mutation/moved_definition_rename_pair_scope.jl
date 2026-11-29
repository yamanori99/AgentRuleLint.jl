include("mutation_lib.jl")

run_source_mutation(;
    name = "moved-definition rename pair scope for exact suppress",
    rel_path = "src/rules/moved_definition.jl",
    needle = "            pop!(list)",
    replacement = "            # pop!(list)",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation/detectors/moved_definition_rename_pair_scope.jl")
        return detector_disabled(cmd; dir = root)
    end,
)
