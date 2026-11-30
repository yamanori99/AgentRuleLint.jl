include("mutation_lib.jl")

run_source_mutation(;
    name = "lint file set honors hostile global excludesFile",
    rel_path = "src/git.jl",
    needle = raw"""        "-c",
            "core.excludesFile=$(empty_attrs)",
    """,
    replacement = "",
    replace_count = 1,
    extra_patches = Pair{String, String}[
        raw"""        "GIT_CONFIG_GLOBAL" => _git_global_config_path(),""" => "",
    ],
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation_verify_file_set_global_excludes.jl")
        return mutation_verify_detected(cmd; dir = root)
    end,
)
