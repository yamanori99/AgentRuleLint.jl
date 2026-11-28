include("mutation_lib.jl")

const _EXCERPT_SPAN_DETECTOR = "test/mutation/detectors/protected_paths_excerpt_span_detector.jl"

assert_detector_alive(_julia_project_cmd(MUTATION_ROOT, _EXCERPT_SPAN_DETECTOR))

run_source_mutation(;
    name = "protected-paths excerpt span line 1",
    rel_path = "src/rules/protected_paths.jl",
    needle = """
            span, anchor = _protected_paths_span_from_file(root, path, anchor)
    """,
    replacement = """
            span = Span(1, 1, 1, 1)
            anchor = 1
    """,
    verify = root -> begin
        cmd = _julia_project_cmd(root, _EXCERPT_SPAN_DETECTOR)
        return detector_disabled(cmd; dir = root)
    end,
)
