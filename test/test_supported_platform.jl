include("platform_wiring_lib.jl")

const _EXPECTED_UNSUPPORTED_MSG =
    "unsupported platform: Windows (AgentRuleLint 0.1.0 supports macOS and Linux only; see https://github.com/yamanori99/AgentRuleLint.jl/issues/99)"

@testset "supported platform" begin
    @testset "platform_unsupported decision (main fail-closed semantics)" begin
        @test !AgentRuleLint.platform_unsupported(false)
        @test AgentRuleLint.platform_unsupported(true)
        @test AgentRuleLint.unsupported_platform_error_message() == _EXPECTED_UNSUPPORTED_MSG
    end

    @testset "windows-support branch: require_supported_platform is a no-op" begin
        @test AgentRuleLint.require_supported_platform!() === nothing
        @test AgentRuleLint.check(ROOT; paths = String[]) isa AgentRuleLint.CheckResult
    end

    @testset "platform.jl has no runtime override hooks" begin
        text = read(joinpath(ROOT, "src", "platform.jl"), String)
        @test !occursin("task_local_storage", text)
        @test !occursin("ScopedValue", text)
        @test !occursin("_TLS_PLATFORM", text)
        @test !occursin("_platform_is_windows", text)
        @test occursin("Sys.iswindows()", text)
    end

    @testset "wiring (JuliaSyntax): guarded entry points" begin
        # Direct: check, _cli_init, run_check_pipeline. Indirect: _cli_check→check,
        # _cli_report→check, _cli_ratchet→run_check_pipeline. Exempt: _cli_explain;
        # --help/--version branches in cli_main are not scanned (new file-reading
        # commands must be added to PLATFORM_GUARDED_ENTRY_POINTS in platform_wiring_lib.jl).
        violations = platform_guard_wiring_violations(ROOT)
        isempty(violations) || error("platform guard wiring:\n" * join(violations, "\n"))
        @test isempty(violations)
    end

    @testset "cli explain, help, and version" begin
        @test AgentRuleLint.cli_main(["explain", "expect-audit"]) == 0
        @test AgentRuleLint.cli_main(["--help"]) == 0
        ver_path = tempname()
        try
            ver_code = open(ver_path, "w") do out_io
                redirect_stdout(out_io) do
                    AgentRuleLint.cli_main(["--version"])
                end
            end
            @test ver_code == 0
            @test occursin(string(AgentRuleLint.AGENTRULELINT_VERSION), read(ver_path, String))
        finally
            rm(ver_path; force = true)
        end
    end
end
