include("mutation_lib.jl")

run_source_mutation(;
    name = "silent-catch capture lambda shadow guard",
    rel_path = "src/syntax/try_catch_analysis.jl",
    needle = """    if kind(node) == KArrow && vname in _binding_node_names(node, pos, src)
            parts = _nontrivia_children(node, pos)
            length(parts) >= 2 || return false
            return _expr_has_value_reference_to_var(parts[2][1], parts[2][2], src, vname, node, pos, true)
    """,
    replacement = """    if kind(node) == KArrow && vname in _binding_node_names(node, pos, src)
            parts = _nontrivia_children(node, pos)
            length(parts) >= 2 || return false # mutation-noop
            return _expr_has_value_reference_to_var(parts[2][1], parts[2][2], src, vname, node, pos, true)
    """,
    verify = root -> begin
        cmd = _julia_project_cmd(
            root,
            "test/mutation_verify_silent_catch_capture_shadow_lambda.jl",
        )
        return mutation_verify_detected(cmd; dir = root)
    end,
)
