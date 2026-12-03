include("mutation_lib.jl")

run_source_mutation(;
    name = "default policy test-integrity disabled",
    rel_path = "src/config.jl",
    needle = """
    const DEFAULT_ACTIVE_BUILTIN_RULE_IDS = (
        \"analysis-incomplete\",
        \"ceiling-ratchet\",
        \"worktree-symlink\",
        \"protected-paths\",
        \"expect-audit\",
        \"silent-catch\",
        \"test-integrity\",
        \"manifest-sync\",
    )
    """,
    replacement = """
    const DEFAULT_ACTIVE_BUILTIN_RULE_IDS = (
        \"analysis-incomplete\",
        \"ceiling-ratchet\",
        \"worktree-symlink\",
        \"protected-paths\",
        \"expect-audit\",
        \"silent-catch\",
        \"manifest-sync\",
    )
    """,
    verify = root -> begin
        script = joinpath("test", "mutation", "detectors", "default_policy_test_integrity_enabled.jl")
        cmd = _julia_project_cmd(root, script)
        return mutation_verify_detected(cmd; dir = root)
    end,
)
