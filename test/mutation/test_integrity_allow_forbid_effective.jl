include("mutation_lib.jl")

run_source_mutation(;
    name = "test-integrity allow must not disable forbid rows",
    rel_path = "src/rules/test_integrity.jl",
    needle = "    base == Level.FORBID && return Level.FORBID",
    replacement = """
    rule = get(policy.rules, TEST_INTEGRITY_RULE, nothing)
    rule !== nothing && rule.level == Level.ALLOW && base == Level.FORBID && return Level.ALLOW
    base == Level.FORBID && return Level.FORBID""",
    verify = root -> begin
        script = joinpath("test", "mutation", "detectors", "test_integrity_allow_forbid_effective.jl")
        cmd = _julia_project_cmd(root, script)
        return mutation_verify_detected(cmd; dir = root)
    end,
)
