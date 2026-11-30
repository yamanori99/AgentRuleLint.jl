include("mutation_lib.jl")

run_source_mutation(;
    name = "test-integrity assertion ratchet must not ignore suite syntax errors",
    rel_path = "src/rules/test_integrity.jl",
    needle = "    fail_closed_parse && return _parse_suite_source_fail_closed(src, filename, syntax_version)",
    replacement = "    fail_closed_parse && return _parse_suite_source_on_syntax_error_relaxed(src, filename, syntax_version)",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation_verify_assertion_ratchet_syntax_hide.jl")
        return mutation_verify_detected(cmd; dir = root)
    end,
)
