include("mutation_lib.jl")
using AgentRuleLint

run_source_mutation(;
    name = "diff filter drops file-level findings again",
    rel_path = "src/diff.jl",
    needle = "        violation_is_file_level(d) && (push!(out, d); continue)\n",
    replacement = "",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation_verify_runtests_file_level_filter.jl")
        return detector_disabled(cmd; dir = root)
    end,
)
