const _DOGFOOD_SCRIPT = joinpath(ROOT, "scripts", "dogfood.sh")

@testset "dogfood.sh bash 3.2 set -u array expansion guards" begin
    include(joinpath(@__DIR__, "dogfood_shell_array_guard_lib.jl"))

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

    @testset "blank lines and comments do not affect audit" begin
        orig = read(_DOGFOOD_SCRIPT, String)
        lines = split(orig, '\n')
        insert!(lines, 40, "")
        insert!(lines, 41, "# padding comment unrelated to arrays")
        insert!(lines, 120, "")
        padded = join(lines, '\n')
        violations, _ = dogfood_shell_array_guard_audit(padded)
        @test isempty(violations)
    end

    @testset "unguarded new array expansion fails with line number" begin
        orig = read(_DOGFOOD_SCRIPT, String)
        inject = "echo \"\${NEW_TEST_ARRAY[@]}\""
        bad = replace(orig, "validate_formats_csv \"\${FORMATS_CSV}\"" => inject * "\nvalidate_formats_csv \"\${FORMATS_CSV}\"")
        violations, _ = dogfood_shell_array_guard_audit(bad)
        @test !isempty(violations)
        hits = filter(v -> v.var == "NEW_TEST_ARRAY", violations)
        @test !isempty(hits)
        hit = first(hits)
        @test hit.line > 0
        @test occursin("NEW_TEST_ARRAY", hit.reason)
    end

    @testset "tokens outside length guard fails" begin
        orig = read(_DOGFOOD_SCRIPT, String)
        needle = "if ((\${#tokens[@]} > 0)); then"
        bad = replace(orig, needle => "if true; then # stripped length guard")
        violations, _ = dogfood_shell_array_guard_audit(bad)
        @test any(v -> v.var == "tokens", violations)
    end

    @testset "ALLOWED_FORMATS reassigned to empty fails naming array" begin
        orig = read(_DOGFOOD_SCRIPT, String)
        bad = orig * "\nALLOWED_FORMATS=()\n"
        violations, _ = dogfood_shell_array_guard_audit(bad)
        @test any(v -> occursin("ALLOWED_FORMATS", v.reason), violations)
    end

    @testset "DOGFOOD_JULIA_CMD uses length die-guard not always-nonempty" begin
        _, records = dogfood_shell_array_guard_audit(read(_DOGFOOD_SCRIPT, String))
        hits = filter(r -> r.var == "DOGFOOD_JULIA_CMD" && r.status != :violation, records)
        @test !isempty(hits)
        @test all(h -> h.status == :length_guard, hits)
        @test !any(h -> h.status == :always_nonempty, hits)
    end
end
