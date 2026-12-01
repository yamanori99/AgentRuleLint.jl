include("mutation_lib.jl")

const _PROBE = raw"""
function _mutable_globals_mutation_probe()
    RULE_BUILTIN_CONFIG_TABLE[] = nothing
end
"""

const _PROBE_RUNNER = "test/mutation/.bracket_assign_probe_runner.jl"

run_source_mutation(;
    name = "no_mutable_globals []= guard",
    rel_path = "test/test_no_mutable_globals.jl",
    needle = raw"\\[\\]\\s*=",
    replacement = raw"\\[\\]\\s*\\z",
    verify = root -> begin
        test_rel = joinpath(root, "test", "test_no_mutable_globals.jl")
        regex_mutated = occursin(raw"\\[\\]\\s*\\z", read(test_rel, String))
        p = joinpath(root, "src", "AgentRuleLint.jl")
        write(p, read(p, String) * "\n" * _PROBE)
        runner = joinpath(root, _PROBE_RUNNER)
        write(
            runner,
            join(
                [
                    "using Test",
                    "const ROOT = $(repr(root))",
                    "include(joinpath(ROOT, \"test\", \"test_no_mutable_globals.jl\"))",
                ],
                '\n',
            ),
        )
        io = IOBuffer()
        cmd = _julia_project_cmd(root, runner)
        proc = run(pipeline(ignorestatus(cmd); stdout = io, stderr = io); wait = true)
        _require_no_signal(proc, "no_mutable_globals []= guard: probe runner")
        log = String(take!(io))
        if occursin("runtime mutation", log)
            return false
        end
        regex_mutated ||
            error("no_mutable_globals []= guard: unmutated guard did not flag bracket-assign probe")
        return true
    end,
)
