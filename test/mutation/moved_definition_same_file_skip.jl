include("mutation_lib.jl")

run_source_mutation(;
    name = "moved-definition reports same-file rename",
    rel_path = "src/rules/moved_definition.jl",
    needle = "for (del_path, deleted) in cands",
    replacement = "for (del_path, deleted) in cands\n            del_path == add_path && continue",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation/detectors/moved_definition_same_file.jl")
        return detector_disabled(cmd; dir = root)
    end,
)
