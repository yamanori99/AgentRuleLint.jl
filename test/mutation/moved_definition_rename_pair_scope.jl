include("mutation_lib.jl")

run_source_mutation(;
    name = "moved-definition rename pair scope for exact suppress",
    rel_path = "src/rules/moved_definition.jl",
    needle = "bk = (old_p, new_p, key[1], key[2])",
    replacement = "bk = (\"\", \"\", key[1], key[2])",
    extra_patches = [
        "bk = (deleted_path, added_path, deleted_name, deleted_fp)" =>
            "bk = (\"\", \"\", deleted_name, deleted_fp)",
    ],
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation/detectors/moved_definition_rename_pair_scope.jl")
        return detector_disabled(cmd; dir = root)
    end,
)