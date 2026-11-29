const _DOGFOOD_SCRIPT = joinpath(ROOT, "scripts", "dogfood.sh")

@testset "dogfood.sh bash 3.2 set -u array expansion guards" begin
    include(joinpath(@__DIR__, "dogfood_shell_array_guard_lib.jl"))

    _SYNTHETIC_REQUIRED = Dict{String, String}()

    function _assert_audit_passes(
            text::AbstractString;
            required_nonempty_constants = _DOGFOOD_ALWAYS_NON_EMPTY_CONSTANTS,
        )
        violations, _ =
            dogfood_shell_array_guard_audit(text; required_nonempty_constants = required_nonempty_constants)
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
            required_nonempty_constants = _DOGFOOD_ALWAYS_NON_EMPTY_CONSTANTS,
        )
        violations, _ =
            dogfood_shell_array_guard_audit(text; required_nonempty_constants = required_nonempty_constants)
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

    function _assert_violation(violations, var::String, line::Int, status::Symbol = :violation)
        hits = filter(v -> v.var == var && v.line == line && v.status == status, violations)
        isempty(hits) && error("expected $(status) for $(var) at line $(line), got: $(violations)")
        return first(hits)
    end

    @testset "main script passes static guard audit" begin
        text = read(_DOGFOOD_SCRIPT, String)
        violations, records = dogfood_shell_array_guard_audit(text)
        @test length(records) >= 1
        if !isempty(violations)
            msgs = [
                "scripts/dogfood.sh:$(v.line): $(v.snippet) — $(v.reason)" for v in violations
            ]
            error("dogfood bash 3.2 array guard violations:\n" * join(msgs, "\n"))
        end
        @test isempty(violations)
        names, cfg_errs = dogfood_always_non_empty_constant_audit(text)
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
        @test any(v -> v.status == :violation && v.var == "CHECK_APPROVAL_ARGS", violations)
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

    @testset "unguarded new array expansion fails with line number" begin
        orig = read(_DOGFOOD_SCRIPT, String)
        inject = "echo \"\${NEW_TEST_ARRAY[@]}\""
        bad = replace(
            orig,
            "validate_formats_csv \"\${FORMATS_CSV}\"" =>
                inject * "\nvalidate_formats_csv \"\${FORMATS_CSV}\"",
        )
        lines = split(bad, '\n')
        exp_ln = findfirst(l -> occursin("NEW_TEST_ARRAY", String(l)), lines)
        exp_ln === nothing && error("injection line missing")
        violations, _ = dogfood_shell_array_guard_audit(bad)
        hit = _assert_violation(violations, "NEW_TEST_ARRAY", exp_ln)
        @test occursin("without bash 3.2 set -u guard", hit.reason)
    end

    @testset "tokens outside length guard fails" begin
        orig = read(_DOGFOOD_SCRIPT, String)
        needle = "if ((\${#tokens[@]} > 0)); then"
        bad = replace(orig, needle => "if true; then # stripped length guard")
        violations, _ = dogfood_shell_array_guard_audit(bad)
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
        violations = _assert_audit_fails(
            script;
            var = "items",
            required_nonempty_constants = _SYNTHETIC_REQUIRED,
        )
        _assert_violation(violations, "items", 8)
    end

    @testset "required constant missing from script fails naming array" begin
        violations, _ = dogfood_shell_array_guard_audit(
            "#!/usr/bin/env bash\nset -u\n",
        )
        _assert_violation(violations, "ALLOWED_FORMATS", 0)
        _assert_violation(violations, "OUTPUT_ARTIFACTS", 0)
    end

    @testset "length assertion scope: top-level covers function defined and called after" begin
        script = raw"""
        #!/usr/bin/env bash
        set -u
        arr=(one)
        [[ ${#arr[@]} -gt 0 ]] || die "empty"
        use_arr() {
          echo "${arr[@]}"
        }
        use_arr
        """
        _assert_audit_passes(script; required_nonempty_constants = _SYNTHETIC_REQUIRED)
    end

    @testset "length assertion scope: top level covers later top level" begin
        script = raw"""
        #!/usr/bin/env bash
        set -u
        arr=(one)
        [[ ${#arr[@]} -gt 0 ]] || die "empty"
        echo "${arr[@]}"
        """
        _assert_audit_passes(script; required_nonempty_constants = _SYNTHETIC_REQUIRED)
    end

    @testset "length assertion scope: reassignment after guard drops coverage" begin
        @testset "read -r -a" begin
            script = raw"""
            #!/usr/bin/env bash
            set -u
            arr=(one)
            [[ ${#arr[@]} -gt 0 ]] || die "empty"
            read -r -a arr <<< "two three"
            echo "${arr[@]}"
            """
            violations = _assert_audit_fails(
                script;
                var = "arr",
                line = 6,
                required_nonempty_constants = _SYNTHETIC_REQUIRED,
            )
            _assert_violation(violations, "arr", 6)
        end
        @testset "clear to empty" begin
            script = raw"""
            #!/usr/bin/env bash
            set -u
            arr=(one)
            [[ ${#arr[@]} -gt 0 ]] || die "empty"
            arr=()
            echo "${arr[@]}"
            """
            violations = _assert_audit_fails(
                script;
                var = "arr",
                line = 6,
                required_nonempty_constants = _SYNTHETIC_REQUIRED,
            )
            _assert_violation(violations, "arr", 6)
        end
        @testset "literal reassign" begin
            script = raw"""
            #!/usr/bin/env bash
            set -u
            arr=(one)
            [[ ${#arr[@]} -gt 0 ]] || die "empty"
            arr=(two)
            echo "${arr[@]}"
            """
            violations = _assert_audit_fails(
                script;
                var = "arr",
                line = 6,
                required_nonempty_constants = _SYNTHETIC_REQUIRED,
            )
            _assert_violation(violations, "arr", 6)
        end
    end

    @testset "expansion after length-guard fi is unguarded" begin
        script = raw"""
        #!/usr/bin/env bash
        set -u
        arr=(one)
        if (( ${#arr[@]} > 0 )); then
          :
        fi
        echo "${arr[@]}"
        """
        violations = _assert_audit_fails(
            script;
            var = "arr",
            line = 7,
            required_nonempty_constants = _SYNTHETIC_REQUIRED,
        )
        _assert_violation(violations, "arr", 7)
    end

    @testset "clearing ALLOWED_FORMATS fails constant rule naming array" begin
        orig = read(_DOGFOOD_SCRIPT, String)
        needle = "ALLOWED_FORMATS=(human json agent)"
        patch = """
        ALLOWED_FORMATS=(human json agent)
        ALLOWED_FORMATS=()
        """
        bad = replace(orig, needle => patch; count = 1)
        lines = split(bad, '\n')
        lit_ln = findfirst(
            l -> occursin(r"^\s*ALLOWED_FORMATS=\(human json agent\)\s*$", String(l)),
            lines,
        )
        lit_ln === nothing && error("ALLOWED_FORMATS literal line not found")
        violations, _ = dogfood_shell_array_guard_audit(bad)
        hit = _assert_violation(violations, "ALLOWED_FORMATS", lit_ln)
        @test occursin("expected exactly one literal assign, found 2", hit.reason)
    end

    @testset "DOGFOOD_JULIA_CMD uses length die-guard not always-nonempty" begin
        _, records = dogfood_shell_array_guard_audit(read(_DOGFOOD_SCRIPT, String))
        hits = filter(r -> r.var == "DOGFOOD_JULIA_CMD" && r.status != :violation, records)
        @test !isempty(hits)
        @test all(h -> h.status == :length_guard, hits)
        @test !any(h -> h.status == :non_empty_constant, hits)
    end
end
