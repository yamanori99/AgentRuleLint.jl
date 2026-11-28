include("mutation_lib.jl")

run_source_mutation(;
    name = "moved-definition alpha bind at binding sites",
    rel_path = "src/syntax/definition_compare.jl",
    needle = "role == :bind && return _bind_alpha!(scope, counter, name)",
    replacement = "role == :bind && return name",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation/detectors/moved_definition_detector.jl")
        return detector_disabled(cmd; dir = root)
    end,
)
