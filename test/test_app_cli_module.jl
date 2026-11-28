include(joinpath(@__DIR__, "app_cli_support.jl"))

@testset "Pkg app vs -m AgentRuleLint (module invoke)" begin
    args = ["check", "test/corpus"]

    cd(_APP_ROOT) do
        module_cmd = _module_cmd(args)
        code_warm_m = _warmup_capture(module_cmd)
        code_m, out_m, err_m = _run_capture(module_cmd)
        @test code_warm_m == code_m
        code_cli = AgentRuleLint.cli_main(args)
        @test code_cli == code_m
    end
end
