include("mutation_lib.jl")

run_source_mutation(;
    name = "test-integrity @test_skip interpolated reason bypass",
    rel_path = "src/rules/test_integrity.jl",
    needle = "_string_node_interpolated(n1, p1) && return true",
    replacement = "false && _string_node_interpolated(n1, p1) && return true",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/test_integrity_mutation_skip_reason.jl")
        return mutation_verify_detected(cmd; dir = root)
    end,
)
