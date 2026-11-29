include("mutation_lib.jl")

const _DETECTOR = "test/mutation/detectors/agent_instructions_preset_detector.jl"

assert_detector_alive(_julia_project_cmd(MUTATION_ROOT, _DETECTOR))

run_source_mutation(;
    name = "agent-instructions preset drop **/AGENTS.md glob",
    rel_path = "src/agent_instructions_preset.jl",
    needle = """
        (\"**/AGENTS.md\", AGENT_INSTRUCTIONS_PRESET_REASON),
    """,
    replacement = "",
    verify = root -> begin
        cmd = _julia_project_cmd(root, _DETECTOR)
        return mutation_verify_detected(cmd; dir = root)
    end,
)
