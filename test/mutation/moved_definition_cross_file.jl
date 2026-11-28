include("mutation_lib.jl")

run_source_mutation(;
    name = "moved-definition cross-file match",
    rel_path = "src/rules/moved_definition.jl",
    needle = "del_path == add_path && continue",
    replacement = "false && del_path == add_path",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation/detectors/moved_definition_detector.jl")
        return detector_disabled(cmd; dir = root)
    end,
)