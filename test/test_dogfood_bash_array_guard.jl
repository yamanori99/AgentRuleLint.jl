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
end
