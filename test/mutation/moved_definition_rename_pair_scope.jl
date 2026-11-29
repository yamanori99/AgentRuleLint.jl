include("mutation_lib.jl")

run_source_mutation(;
    name = "moved-definition rename pair scope for exact suppress",
    rel_path = "src/rules/moved_definition.jl",
    needle = "protected, _ = classify_protected_path(del_path, policy)",
    replacement = "del_path != add_path && continue\n            protected, _ = classify_protected_path(del_path, policy)",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation/detectors/moved_definition_rename_pair_scope.jl")
        return detector_disabled(cmd; dir = root)
    end,
)
