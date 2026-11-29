include(joinpath(@__DIR__, "app_cli_support.jl"))

@testset "Pkg app vs -m AgentRuleLint (offline app bin)" begin
    args = ["check", "test/corpus"]
    project_toml_before = read(_PROJECT_TOML)

    cd(_APP_ROOT) do
        module_cmd = _module_cmd(args)
        _warmup_capture(module_cmd)
        code_m, out_m, err_m = _run_capture(module_cmd)

        staging_root = ""
        depot = mktempdir()
        try
            _, staging_root = _stage_package_for_apps_develop(_APP_ROOT)
            _seed_depot_for_offline_apps!(depot, first(DEPOT_PATH))
            develop = addenv(
                Cmd(
                    [
                        _JULIA,
                        "--startup-file=no",
                        "-e",
                        "using Pkg; Pkg.Apps.develop(path=ARGS[1])",
                        staging_root,
                    ]
                ),
                "JULIA_DEPOT_PATH" => depot,
                "JULIA_LOAD_PATH" => "@:@stdlib",
                "JULIA_PKG_OFFLINE" => "true",
            )
            develop_proc = run(ignorestatus(develop), wait = true)
            @test develop_proc.exitcode == 0

            app_bin = joinpath(depot, "bin", "agentrulelint")
            @test isfile(app_bin)

            app_cmd = addenv(
                Cmd(vcat([app_bin], args)),
                "JULIA_DEPOT_PATH" => depot,
                "JULIA_LOAD_PATH" => "@:@stdlib",
            )
            code_warm_app = _warmup_capture(app_cmd)
            code_app, out_app, err_app = _run_capture(app_cmd)
            @test code_warm_app == code_app

            @test code_app == code_m
            @test _normalize_git_header_executable(out_app) == _normalize_git_header_executable(out_m)
            @test err_app == err_m
        finally
            if !isempty(staging_root)
                rm(dirname(staging_root); recursive = true, force = true)
            end
            rm(depot; recursive = true, force = true)
        end
    end

    @test read(_PROJECT_TOML) == project_toml_before
end
