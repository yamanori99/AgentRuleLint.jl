@testset "dogfood.sh bash 3.2 set -u array expansion guards" begin
    include(joinpath(@__DIR__, "dogfood_shell_array_guard_lib.jl"))
    const _DOGFOOD_SCRIPT = joinpath(ROOT, "scripts", "dogfood.sh")

    @testset "main script passes static guard audit" begin
        violations, records = dogfood_shell_array_guard_audit(read(_DOGFOOD_SCRIPT, String))
        @test length(records) >= 1
        if !isempty(violations)
            msgs = [
                "scripts/dogfood.sh:$(v.line): $(v.snippet) — $(v.reason)" for v in violations
            ]
            error("dogfood bash 3.2 array guard violations:\n" * join(msgs, "\n"))
        end
        @test isempty(violations)
    end

    @testset "unguarded copy fails static guard audit" begin
        orig = read(_DOGFOOD_SCRIPT, String)
        needle = "\${CHECK_APPROVAL_ARGS[@]+\"\${CHECK_APPROVAL_ARGS[@]}\"}"
        replacement = "\"\${CHECK_APPROVAL_ARGS[@]}\""
        occursin(needle, orig) || error("mutation needle missing in scripts/dogfood.sh")
        bad = replace(orig, needle => replacement; count = 1)
        bad == orig && error("guard removal left script unchanged")
        violations, _ = dogfood_shell_array_guard_audit(bad)
        @test !isempty(violations)
        @test any(v -> v.var == "CHECK_APPROVAL_ARGS", violations)
    end
end
