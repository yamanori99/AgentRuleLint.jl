include("platform_test_helpers.jl")

@testset "supported platform" begin
    @testset "platform_unsupported decision" begin
        @test !AgentRuleLint.platform_unsupported(false)
        @test AgentRuleLint.platform_unsupported(true)
    end

    @testset "Windows: check throws ConfigError" begin
        with_simulated_windows() do
            @test_throws AgentRuleLint.ConfigError AgentRuleLint.check(ROOT)
        end
    end

    @testset "Windows: CLI repo commands exit 2 with message" begin
        err_path = tempname()
        for argv in (["check"], ["init"], ["ratchet", "--write"], ["report", "v1:0" * "0"^39])
            code = open(err_path, "w") do err_io
                redirect_stderr(err_io) do
                    with_simulated_windows() do
                        AgentRuleLint.cli_main(argv)
                    end
                end
            end
            err = read(err_path, String)
            @test code == 2
            for snip in UNSUPPORTED_PLATFORM_SNIPPETS
                @test occursin(snip, err)
            end
        end
        rm(err_path; force = true)
    end

    @testset "Windows: explain, help, and version still work" begin
        with_simulated_windows() do
            @test AgentRuleLint.cli_main(["explain", "expect-audit"]) == 0
            @test AgentRuleLint.cli_main(["--help"]) == 0
            ver_path = tempname()
            ver_code = open(ver_path, "w") do out_io
                redirect_stdout(out_io) do
                    AgentRuleLint.cli_main(["--version"])
                end
            end
            @test ver_code == 0
            @test occursin(string(AgentRuleLint.AGENTRULELINT_VERSION), read(ver_path, String))
            rm(ver_path; force = true)
        end
    end

    @testset "wiring: repo entry points call require_supported_platform!" begin
        arl = read(joinpath(ROOT, "src", "AgentRuleLint.jl"), String)
        run = read(joinpath(ROOT, "src", "runner.jl"), String)
        needle = "require_supported_platform!()"
        @test occursin("function check(root::AbstractString; kwargs...)\n    $needle", arl)
        @test occursin("function _cli_init(::Vector{String}, ::Dict)\n    $needle", arl)
        @test occursin("function run_check_pipeline(root::AbstractString; kwargs...)\n    $needle", run)
        run_check_chunk = split(run, "function run_check(root::AbstractString; kwargs...)")[2]
        run_check_chunk = first(split(run_check_chunk, "function run_check_pipeline"))
        @test !occursin(needle, run_check_chunk)
        @test occursin("_cli_check", arl) && occursin("check(\n        root;", arl)
        @test occursin("_cli_report", arl) && occursin("check(root)", arl)
        @test occursin("_cli_ratchet", arl) && occursin("run_check_pipeline(", arl)
        explain_body = split(arl, "function _cli_explain")[2]
        explain_body = first(split(explain_body, "\nend\n"))
        @test !occursin("require_supported_platform!()", explain_body)
    end
end
