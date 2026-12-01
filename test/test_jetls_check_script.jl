@testset "jetls-check script" begin
    _SOURCE_JETLS = joinpath(ROOT, ".github", "jetls-check.sh")
    _PIN_PATH = joinpath(ROOT, ".github", "julia-ci-version")
    _CI_BASELINE = strip(read(_PIN_PATH, String))

    function _write_stub_jetls!(bin_dir::AbstractString)
        path = joinpath(bin_dir, "jetls")
        open(path, "w") do io
            write(
                io,
                raw"""#!/usr/bin/env bash
                set -euo pipefail
                sub="${1:-}"
                if [[ "${sub}" == "version" ]]; then
                  echo "jetls version stub, julia version ${STUB_JETLS_JULIA_VERSION:-1.13.0}"
                  exit 0
                fi
                if [[ "${sub}" == "check" ]]; then
                  if [[ -n "${JETLS_STUB_ASSERT_CHECK_ARGS:-}" ]]; then
                    printf '%s\n' "$*" >> "${JETLS_STUB_ASSERT_CHECK_ARGS}"
                  fi
                  if [[ -n "${JETLS_STUB_ASSERT_APPS_CMD:-}" ]]; then
                    if [[ -n "${JULIA_APPS_JULIA_CMD:-}" ]]; then
                      printf 'apps_cmd=%s\n' "${JULIA_APPS_JULIA_CMD}" >> "${JETLS_STUB_ASSERT_APPS_CMD}"
                    else
                      printf 'apps_cmd=\n' >> "${JETLS_STUB_ASSERT_APPS_CMD}"
                    fi
                  fi
                  exit "${STUB_JETLS_CHECK_EXIT:-0}"
                fi
                echo "stub jetls: unexpected invocation: $*" >&2
                exit 125
                """,
            )
        end
        chmod(path, 0o755)
        return path
    end

    function _write_stub_julia_selector!(bin_dir::AbstractString, bindir_out::AbstractString)
        path = joinpath(bin_dir, "julia")
        open(path, "w") do io
            println(
                io,
                """
                #!/usr/bin/env bash
                set -euo pipefail
                if [[ "\$*" == *BINDIR* && "\$*" == *joinpath* ]]; then
                  printf '%s\\n' "$(bindir_out)"
                  exit 0
                fi
                echo "stub julia: unexpected args: \$*" >&2
                exit 125
                """,
            )
        end
        chmod(path, 0o755)
        return path
    end

    function _run_jetls_check(; extra_env = Pair{String, String}[])
        cmd = `bash $(_SOURCE_JETLS)`
        env_pairs = Pair{String, Union{String, Nothing}}[
            "JETLS_JULIA" => nothing,
            "JULIA_APPS_JULIA_CMD" => nothing,
        ]
        for (k, v) in extra_env
            env_pairs = [p for p in env_pairs if first(p) != k]
            push!(env_pairs, k => v)
        end
        stdout = IOBuffer()
        stderr = IOBuffer()
        proc = withenv(env_pairs...) do
            return run(ignorestatus(pipeline(setenv(cmd; dir = ROOT); stdout, stderr)), wait = true)
        end
        return (proc, String(take!(stdout)), String(take!(stderr)))
    end

    function _test_jetls_exit_ok(proc, out::AbstractString, err::AbstractString)
        if proc.exitcode != 0
            println(stderr, "--- jetls-check failed (exit=$(proc.exitcode)) ---")
            isempty(err) || println(stderr, "--- stderr ---\n", err)
            isempty(out) || println(stderr, "--- stdout ---\n", out)
        end
        return proc.exitcode == 0
    end

    _stub_path(bindir::AbstractString) = bindir * ":" * get(ENV, "PATH", "/usr/bin:/bin")

    @testset "Julia version mismatch fails closed" begin
        bindir = mktempdir()
        try
            _write_stub_jetls!(bindir)
            proc, _out, err = _run_jetls_check(
                extra_env = [
                    "PATH" => _stub_path(bindir),
                    "STUB_JETLS_JULIA_VERSION" => "1.14.0-beta1",
                ],
            )
            @test proc.exitcode != 0
            @test occursin("1.14", err) || occursin("1.14", _out)
            @test occursin(_CI_BASELINE, err) || occursin(_CI_BASELINE, _out)
            hint = "JETLS_JULIA=\"julia +$(_CI_BASELINE)\""
            @test occursin(hint, err) || occursin(hint, _out)
        finally
            rm(bindir, recursive = true, force = true)
        end
    end

    @testset "matching Julia version runs jetls check" begin
        bindir = mktempdir()
        try
            _write_stub_jetls!(bindir)
            proc, _out, _err = _run_jetls_check(
                extra_env = [
                    "PATH" => _stub_path(bindir),
                    "STUB_JETLS_JULIA_VERSION" => _CI_BASELINE * ".4",
                    "STUB_JETLS_CHECK_EXIT" => "0",
                ],
            )
            @test _test_jetls_exit_ok(proc, _out, _err)
        finally
            rm(bindir, recursive = true, force = true)
        end
    end

    @testset "jetls check is not invoked with --threads" begin
        bindir = mktempdir()
        args_log = joinpath(mktempdir(), "check_args.log")
        try
            _write_stub_jetls!(bindir)
            proc, _out, _err = _run_jetls_check(
                extra_env = [
                    "PATH" => _stub_path(bindir),
                    "STUB_JETLS_JULIA_VERSION" => _CI_BASELINE * ".0",
                    "STUB_JETLS_CHECK_EXIT" => "0",
                    "JETLS_STUB_ASSERT_CHECK_ARGS" => args_log,
                ],
            )
            @test _test_jetls_exit_ok(proc, _out, _err)
            logged = isfile(args_log) ? read(args_log, String) : ""
            @test !isempty(logged)
            @test !occursin("--threads", logged)
        finally
            rm(bindir, recursive = true, force = true)
            isfile(args_log) && rm(args_log, force = true)
        end
    end

    @testset "JETLS_JULIA sets JULIA_APPS_JULIA_CMD for this run only" begin
        bindir = mktempdir()
        apps_log = joinpath(mktempdir(), "apps_cmd.log")
        fake_julia = joinpath(bindir, "fake", "julia")
        mkpath(dirname(fake_julia))
        open(fake_julia, "w") do io
            write(io, "#!/bin/sh\necho stub\n")
        end
        chmod(fake_julia, 0o755)
        try
            _write_stub_jetls!(bindir)
            _write_stub_julia_selector!(bindir, fake_julia)
            prior_apps = get(ENV, "JULIA_APPS_JULIA_CMD", "UNSET_TEST_MARKER")
            proc, _out, _err = _run_jetls_check(
                extra_env = [
                    "PATH" => _stub_path(bindir),
                    "JETLS_JULIA" => "julia",
                    "STUB_JETLS_JULIA_VERSION" => _CI_BASELINE * ".0",
                    "STUB_JETLS_CHECK_EXIT" => "0",
                    "JETLS_STUB_ASSERT_APPS_CMD" => apps_log,
                ],
            )
            @test _test_jetls_exit_ok(proc, _out, _err)
            logged = isfile(apps_log) ? read(apps_log, String) : ""
            @test occursin("apps_cmd=$(fake_julia)", logged)
            @test get(ENV, "JULIA_APPS_JULIA_CMD", "UNSET_TEST_MARKER") == prior_apps
        finally
            rm(bindir, recursive = true, force = true)
            isfile(apps_log) && rm(apps_log, force = true)
        end
    end
end
