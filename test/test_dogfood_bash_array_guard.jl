const _DOGFOOD_SCRIPT = joinpath(ROOT, "scripts", "dogfood.sh")

function _assert_audit_passes(text::AbstractString)
    violations, _ = dogfood_shell_array_guard_audit(text)
    if !isempty(violations)
        msgs = ["$(v.line): $(v.var) — $(v.reason)" for v in violations]
        error("expected pass, got violations:\n" * join(msgs, "\n"))
    end
    return nothing
end

function _assert_audit_fails(
        text::AbstractString;
        var::Union{Nothing, String} = nothing,
        line::Union{Nothing, Int} = nothing,
    )
    violations, _ = dogfood_shell_array_guard_audit(text)
    isempty(violations) && error("expected violations, audit passed")
    if var !== nothing
        any(v -> v.var == var, violations) ||
            error("expected violation for $(var), got: $(violations)")
    end
    if line !== nothing
        any(v -> v.line == line, violations) ||
            error("expected violation at line $(line), got: $(violations)")
    end
    return violations
end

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
        names, cfg_errs = dogfood_always_non_empty_constant_audit(read(_DOGFOOD_SCRIPT, String))
        @test isempty(cfg_errs)
        @test names == sort(["ALLOWED_FORMATS", "OUTPUT_ARTIFACTS"])
    end

    @testset "unguarded copy fails static guard audit" begin
        orig = read(_DOGFOOD_SCRIPT, String)
        needle = "\${CHECK_APPROVAL_ARGS[@]+\"\${CHECK_APPROVAL_ARGS[@]}\"}"
        replacement = "\"\${CHECK_APPROVAL_ARGS[@]}\""
        occursin(needle, orig) || error("mutation needle missing in scripts/dogfood.sh")
        bad = replace(orig, needle => replacement; count = 1)
        bad == orig && error("guard removal left script unchanged")
        violations = _assert_audit_fails(bad; var = "CHECK_APPROVAL_ARGS")
        @test !isempty(violations)
    end

    @testset "line-shifted copy still passes (comments and blank lines)" begin
        orig = read(_DOGFOOD_SCRIPT, String)
        lines = split(orig, '\n')
        insert!(lines, 45, "# padding for audit stability")
        insert!(lines, 120, "")
        insert!(lines, 200, "# another comment")
        padded = join(lines, '\n')
        _assert_audit_passes(padded)
    end

    @testset "new unguarded array expansion fails with line" begin
        orig = read(_DOGFOOD_SCRIPT, String)
        needle = "ALLOWED_FORMATS=(human json agent)"
        injection = """
        ALLOWED_FORMATS=(human json agent)
        _EXTRA_TEST_ARRAY=(needle)
        echo \"\${_EXTRA_TEST_ARRAY[@]}\"
        """
        occursin(needle, orig) || error("needle missing")
        bad = replace(orig, needle => injection; count = 1)
        _assert_audit_fails(bad; var = "_EXTRA_TEST_ARRAY")
    end

    @testset "tokens expansion outside length guard fails" begin
        orig = read(_DOGFOOD_SCRIPT, String)
        needle = "  [[ \"\${found}\" -eq 1 ]] || die_setup \"FORMATS must include at least one allowed format\""
        patch = """
          echo \"\${tokens[@]}\"
          [[ \"\${found}\" -eq 1 ]] || die_setup \"FORMATS must include at least one allowed format\"
        """
        occursin(needle, orig) || error("tokens guard anchor missing")
        bad = replace(orig, needle => patch; count = 1)
        violations = _assert_audit_fails(bad; var = "tokens")
        @test any(v -> v.var == "tokens" && v.status == :violation, violations)
    end

    @testset "length assertion scope: same function only" begin
        script = raw"""
        #!/usr/bin/env bash
        set -u
        func_a() {
          [[ ${#items[@]} -gt 0 ]] || die "empty"
          echo "${items[@]}"
        }
        func_b() {
          echo "${items[@]}"
        }
        """
        violations = _assert_audit_fails(script; var = "items")
        @test any(v -> v.var == "items" && v.status == :violation, violations)
    end

    @testset "length assertion scope: top level covers later top level" begin
        script = raw"""
        #!/usr/bin/env bash
        set -u
        arr=(one)
        [[ ${#arr[@]} -gt 0 ]] || die "empty"
        echo "${arr[@]}"
        """
        _assert_audit_passes(script)
    end

    @testset "clearing ALLOWED_FORMATS fails constant rule naming array" begin
        orig = read(_DOGFOOD_SCRIPT, String)
        needle = "ALLOWED_FORMATS=(human json agent)"
        patch = """
        ALLOWED_FORMATS=(human json agent)
        ALLOWED_FORMATS=()
        """
        bad = replace(orig, needle => patch; count = 1)
        violations, cfg = dogfood_shell_array_guard_audit(bad)
        @test !isempty(cfg) || !isempty(violations)
        @test any(
            r -> r.var == "ALLOWED_FORMATS" &&
                occursin("ALLOWED_FORMATS", r.var) &&
                (r.status == :violation),
            vcat(violations, cfg),
        )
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
        @test !any(h -> h.status == :non_empty_constant, hits)
    end

    @testset "length guard scope: assertion in other function fails with line" begin
        script = read(_DOGFOOD_SCRIPT, String)
        patch = """

        guard_host_only() {
          [[ \${#CROSS_FN[@]} -gt 0 ]] || die_setup "empty"
        }

        echo \"\${CROSS_FN[@]}\"
        """
        bad = script * patch
        violations = _assert_audit_fails(bad; var = "CROSS_FN")
        v = only(filter(x -> x.var == "CROSS_FN", violations))
        @test v.line > 0
        @test occursin("CROSS_FN", v.reason)
    end

    @testset "length guard scope: read -a after assertion fails with line" begin
        script = read(_DOGFOOD_SCRIPT, String)
        patch = """
        [[ \${#READ_AFTER[@]} -gt 0 ]] || die_setup "empty"
        echo x | read -r -a READ_AFTER
        echo \"\${READ_AFTER[@]}\"
        """
        bad = script * patch
        violations = _assert_audit_fails(bad; var = "READ_AFTER")
        v = only(filter(x -> x.var == "READ_AFTER", violations))
        @test v.line > 0
    end

    @testset "length guard scope: reassignment after assertion fails with line" begin
        script = read(_DOGFOOD_SCRIPT, String)
        patch = """
        [[ \${#REASSIGN_AFTER[@]} -gt 0 ]] || die_setup "empty"
        REASSIGN_AFTER=()
        echo \"\${REASSIGN_AFTER[@]}\"
        """
        bad = script * patch
        violations = _assert_audit_fails(bad; var = "REASSIGN_AFTER")
        v = only(filter(x -> x.var == "REASSIGN_AFTER", violations))
        @test v.line > 0
    end

    @testset "length guard scope: expansion after if-fi block fails with line" begin
        script = read(_DOGFOOD_SCRIPT, String)
        patch = """
        if ((\${#AFTER_FI[@]} > 0)); then
          :
        fi
        echo \"\${AFTER_FI[@]}\"
        """
        bad = script * patch
        violations = _assert_audit_fails(bad; var = "AFTER_FI")
        v = only(filter(x -> x.var == "AFTER_FI", violations))
        @test v.line > 0
    end

    @testset "main script still passes after scope rules" begin
        _assert_audit_passes(read(_DOGFOOD_SCRIPT, String))
    end
end
