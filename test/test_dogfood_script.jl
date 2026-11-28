@testset "dogfood script" begin
    _SOURCE_DOGFOOD = joinpath(ROOT, "scripts", "dogfood.sh")
    _STUB_LONG = "DOGFOOD_STUB_UNIQUE_$(repeat("x", 4096))"
    _BASE_REF = "base-tip"

    function _write_fake_julia!(path::AbstractString)
        open(path, "w") do io
            write(
                io,
                raw"""#!/usr/bin/env bash
                set -euo pipefail
                if [[ -n "${DOGFOOD_STUB_ASSERT_LOG:-}" ]]; then
                  printf '%s\n' "$*" >> "${DOGFOOD_STUB_ASSERT_LOG}"
                fi
                if [[ "$*" == *"Pkg.instantiate"* ]] || [[ "$*" == *"Pkg.precompile"* ]]; then
                  if [[ "${STUB_FAIL_INSTANTIATE:-}" == "1" ]]; then
                    exit 1
                  fi
                  exit 0
                fi
                if [[ "$*" == *"--version"* ]]; then
                  echo "julia version 1.13.4"
                  exit 0
                fi
                if [[ "$*" != *"AgentRuleLint check"* ]]; then
                  echo "fake julia: unexpected args: $*" >&2
                  exit 125
                fi
                fmt=""
                diff_arg=""
                cfg_arg=""
                out_arg=""
                while (($#)); do
                  case "$1" in
                    --format) fmt="$2"; shift 2 ;;
                    --diff) diff_arg="$2"; shift 2 ;;
                    --config-from) cfg_arg="$2"; shift 2 ;;
                    --output) out_arg="$2"; shift 2 ;;
                    *) shift ;;
                  esac
                done
                [[ -n "${fmt}" ]] || { echo "missing --format" >&2; exit 125; }
                exit_code="${STUB_HUMAN_EXIT:-${STUB_EXIT:-0}}"
                line="${STUB_HUMAN_LINE:-ok}"
                if [[ "${fmt}" == "human" ]]; then
                  printf '%s\n' "${line}"
                  exit "${exit_code}"
                fi
                if [[ "${fmt}" == "json" ]]; then
                  [[ -n "${out_arg}" ]] || { echo "missing --output" >&2; exit 125; }
                  printf '' > "${out_arg}"
                  : > "${out_arg%.jsonl}.stderr" 2>/dev/null || true
                  exit "${exit_code}"
                fi
                printf 'fmt-%s\n' "${fmt}"
                exit "${exit_code}"
                """,
            )
        end
        chmod(path, 0o755)
        return path
    end

    function _two_commit_repo()
        dir = mktempdir()
        init_git_repo!(dir)
        mkpath(joinpath(dir, "scripts"))
        cp(_SOURCE_DOGFOOD, joinpath(dir, "scripts", "dogfood.sh"))
        chmod(joinpath(dir, "scripts", "dogfood.sh"), 0o755)
        write(joinpath(dir, "Project.toml"), "name = \"StubPkg\"\nversion = \"0.0.1\"\n")
        write(joinpath(dir, "src.jl"), "v = 1\n")
        git_commit_all!(dir, "base")
        run_git_cmd(dir, "branch", _BASE_REF, "HEAD"; cwd = dir)
        write(joinpath(dir, "src.jl"), "v = 2\n")
        git_commit_all!(dir, "head")
        return dir
    end

    function _merge_base(repo::AbstractString)
        return strip(git_read(repo, "merge-base", _BASE_REF, "HEAD"))
    end

    function _install_fake_julia_bin()
        bindir = mktempdir()
        _write_fake_julia!(joinpath(bindir, "julia"))
        return bindir
    end

    function _run_dogfood(
            repo::AbstractString,
            fake_julia_dir::AbstractString;
            output_dir = nothing,
            extra_env = Pair{String, String}[],
            noclobber = false,
            assert_log = nothing,
        )
        repo = abspath(String(repo))
        script = joinpath(repo, "scripts", "dogfood.sh")
        out_arg = output_dir === nothing ? "" : abspath(String(output_dir))
        args = String[_BASE_REF]
        if out_arg != ""
            push!(args, out_arg, "human,json")
        else
            push!(args, "human,json")
        end
        argv = String["bash"]
        if noclobber
            push!(argv, "-o", "noclobber")
        end
        push!(argv, "--", script)
        append!(argv, args)
        cmd = Cmd(argv)
        env_pairs = Pair{String, Union{String, Nothing}}[
            "PATH" => "$(fake_julia_dir):$(get(ENV, "PATH", ""))",
            "HOME" => nothing,
            "GIT_CONFIG_GLOBAL" => nothing,
            "GIT_CONFIG_NOSYSTEM" => nothing,
            "DOGFOOD_STUB_ASSERT_LOG" => assert_log === nothing ? nothing : String(assert_log),
            "STUB_HUMAN_EXIT" => nothing,
            "STUB_HUMAN_LINE" => nothing,
            "STUB_FAIL_INSTANTIATE" => nothing,
            "STUB_EXIT" => nothing,
        ]
        for (k, v) in extra_env
            env_pairs = [p for p in env_pairs if first(p) != k]
            push!(env_pairs, k => v)
        end
        stdout = IOBuffer()
        stderr = IOBuffer()
        proc = withenv(env_pairs...) do
            return run(
                ignorestatus(pipeline(setenv(cmd; dir = repo); stdout, stderr)),
                wait = true,
            )
        end
        wt_lines = split(strip(git_read(repo, "worktree", "list")), '\n')
        wt_count = count(!isempty, wt_lines)
        out_str = String(take!(stdout))
        err_str = String(take!(stderr))
        meta = if output_dir !== nothing && isfile(joinpath(String(output_dir), "meta.json"))
            JSON.parsefile(joinpath(String(output_dir), "meta.json"))
        else
            nothing
        end
        return (proc, out_str, err_str, out_arg, wt_count, meta)
    end

    function _parse_dogfood_dir(out::AbstractString)
        m = match(r"dogfood: exit=\d+ dir=(.+)$", out)
        return m === nothing ? nothing : strip(m.captures[1])
    end

    @testset "linter exit 1 leaves meta and closing line (set -e safe)" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        out = mktempdir()
        try
            proc, stdout, _stderr, _out, wt, meta = _run_dogfood(
                repo,
                bindir;
                output_dir = out,
                extra_env = ["STUB_HUMAN_EXIT" => "1"],
            )
            @test proc.exitcode == 1
            @test wt == 1
            @test meta !== nothing
            @test meta["human_exit_code"] == 1
            @test occursin("dogfood: exit=1 dir=$(out)", stdout)
            @test isfile(joinpath(out, "meta.json"))
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "worktree removed after exit 0" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        out = mktempdir()
        try
            proc, _stdout, _stderr, _out, wt, _meta = _run_dogfood(repo, bindir; output_dir = out)
            @test proc.exitcode == 0
            @test wt == 1
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "setup failure uses exit 125" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        out = mktempdir()
        try
            proc, _stdout, stderr, _out, wt, _meta = _run_dogfood(
                repo,
                bindir;
                output_dir = out,
                extra_env = ["STUB_FAIL_INSTANTIATE" => "1"],
            )
            @test proc.exitcode == 125
            @test occursin("dogfood: setup:", stderr)
            @test wt == 1
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "noclobber refuses existing human.log in caller output dir" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        out = mktempdir()
        try
            write(joinpath(out, "human.log"), "stale\n")
            proc, _stdout, stderr, _out, wt, _meta = _run_dogfood(
                repo,
                bindir;
                output_dir = out,
                noclobber = true,
            )
            @test proc.exitcode == 125
            @test occursin("human.log", stderr)
            @test wt == 1
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "concurrent default output directories differ" begin
        bindir = _install_fake_julia_bin()
        try
            t_a = Threads.@spawn begin
                r = _two_commit_repo()
                try
                    return _run_dogfood(r, bindir)
                finally
                    rm(r; force = true, recursive = true)
                end
            end
            t_b = Threads.@spawn begin
                r = _two_commit_repo()
                try
                    return _run_dogfood(r, bindir)
                finally
                    rm(r; force = true, recursive = true)
                end
            end
            pa, pb = fetch(t_a), fetch(t_b)
            @test pa[1].exitcode == 0
            @test pb[1].exitcode == 0
            dir_a = _parse_dogfood_dir(pa[2])
            dir_b = _parse_dogfood_dir(pb[2])
            @test dir_a !== nothing && dir_b !== nothing
            @test dir_a != dir_b
        finally
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "human log not truncated" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        out = mktempdir()
        try
            proc, stdout, _stderr, _out, _wt, _meta = _run_dogfood(
                repo,
                bindir;
                output_dir = out,
                extra_env = ["STUB_HUMAN_LINE" => _STUB_LONG],
            )
            @test proc.exitcode == 0
            logged = read(joinpath(out, "human.log"), String)
            @test occursin(_STUB_LONG, logged)
            @test occursin(_STUB_LONG, stdout)
            @test length(logged) >= length(_STUB_LONG)
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "stub receives expected check arguments" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        out = mktempdir()
        assert_log = joinpath(out, "assert.log")
        mb = _merge_base(repo)
        try
            proc, _stdout, _stderr, _out, _wt, _meta = _run_dogfood(
                repo,
                bindir;
                output_dir = out,
                assert_log = assert_log,
            )
            @test proc.exitcode == 0
            log = read(assert_log, String)
            @test occursin("--diff", log)
            @test occursin(mb, log)
            @test occursin("--config-from", log)
            @test occursin(_BASE_REF, log)
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "human and json always run when formats omit human" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        out = mktempdir()
        assert_log = joinpath(out, "assert.log")
        try
            script = joinpath(repo, "scripts", "dogfood.sh")
            cmd = `bash $script $_BASE_REF $out json`
            withenv(
                "PATH" => "$(bindir):$(get(ENV, "PATH", ""))",
                "DOGFOOD_STUB_ASSERT_LOG" => assert_log,
                "HOME" => nothing,
                "GIT_CONFIG_GLOBAL" => nothing,
                "GIT_CONFIG_NOSYSTEM" => nothing,
            ) do
                run(ignorestatus(setenv(cmd; dir = repo)), wait = true)
            end
            log = read(assert_log, String)
            @test count(r"--format", log) >= 2
            @test occursin("--format", log) && occursin(" human", log)
            @test occursin("--format", log) && occursin(" json", log)
            @test isfile(joinpath(out, "human.log"))
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end
end
