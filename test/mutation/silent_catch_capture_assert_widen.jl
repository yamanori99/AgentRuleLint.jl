include("mutation_lib.jl")

run_source_mutation(;
    name = "silent-catch captured-exception exemption widen",
    rel_path = "src/syntax/try_catch_analysis.jl",
    needle = """    _identifier_is_field_name(node, pos, parent, ppos) && return false
    """,
    replacement = """    false && _identifier_is_field_name(node, pos, parent, ppos) && return false
    """,
    verify = root -> begin
        cmd = _julia_project_cmd(
            root,
            "test/mutation_verify_silent_catch_capture_field_widen.jl",
        )
        return mutation_verify_detected(cmd; dir = root)
    end,
)
