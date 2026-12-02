@testset "dogfood script" begin
    _SOURCE_DOGFOOD = joinpath(ROOT, "scripts", "dogfood.sh")
    _STUB_LONG = "DOGFOOD_STUB_UNIQUE_$(repeat("x", 4096))"
    _BASE_REF = "base-tip"

    function _dogfood_cmd_env(env_pairs)
        env = copy(ENV)
        for (k, v) in env_pairs
            if v === nothing
                delete!(env, k)
            else
                env[k] = String(v)
            end
        end
        return env
    end

    function _dogfood_run_subprocess(cmd::Cmd, dir::AbstractString, env_pairs; stdout, stderr)
        env = _dogfood_cmd_env(env_pairs)
        return run(
            ignorestatus(pipeline(setenv(cmd, env; dir = dir); stdout, stderr)),
            wait = true,
        )
    end

    function _dogfood_allowed_formats_definition_line(script::AbstractString)
        lines = split(read(script, String), '\n')
        hits = String[]
        for raw in lines
            line = strip(raw)
            startswith(line, "ALLOWED_FORMATS=(") || continue
            push!(hits, line)
        end
        if isempty(hits)
            error("scripts/dogfood.sh: no ALLOWED_FORMATS=( line")
        end
        if length(hits) != 1
            error(
                "scripts/dogfood.sh: expected exactly one ALLOWED_FORMATS=( line, found $(length(hits))",
            )
        end
        m = match(r"^ALLOWED_FORMATS=\((.*)\)\s*$", hits[1])
        m === nothing && error("scripts/dogfood.sh: malformed ALLOWED_FORMATS line: $(hits[1])")
        return hits[1], m
    end

    function _dogfood_allowed_formats_from_shell(script::AbstractString)
        _, m = _dogfood_allowed_formats_definition_line(script)
        inner = strip(String(m.captures[1]))
        tokens =
            isempty(inner) ? String[] :
            sort(String.(filter(!isempty, split(inner))))
        return tokens
    end

    function _dogfood_allowed_formats_message_order(script::AbstractString)
        _, m = _dogfood_allowed_formats_definition_line(script)
        inner = strip(String(m.captures[1]))
        return isempty(inner) ? String[] : String.(filter(!isempty, split(inner)))
    end

    function _dogfood_forbid_extra_allowed_formats_assignments(script::AbstractString)
        write_patterns = [
            r"ALLOWED_FORMATS\s*\+=",
            r"ALLOWED_FORMATS\[[^]]+\]\s*=",
            r"(?<![=#])\bALLOWED_FORMATS\s*=",
            r"\bread\b[^#;\n|&]*ALLOWED_FORMATS",
            r"\bmapfile\b[^#;\n|&]*ALLOWED_FORMATS",
            r"\bunset\b[^#;\n|&]*ALLOWED_FORMATS",
            r"\bdeclare\b[^#;\n|&]*ALLOWED_FORMATS",
            r"\blocal\b[^#;\n|&]*ALLOWED_FORMATS",
            r"printf\s+-v\s+ALLOWED_FORMATS",
            r"\beval\b[^#;\n|&]*ALLOWED_FORMATS",
        ]
        read_only = r"\$\{#ALLOWED_FORMATS\[@\]\}|\$\{ALLOWED_FORMATS\[@\]\}"
        def_count = 0
        for (lineno, raw) in enumerate(split(read(script, String), '\n'))
            occursin("ALLOWED_FORMATS", raw) || continue
            line = strip(raw)
            if occursin(r"^\s*#", line)
                error(
                    "scripts/dogfood.sh:$(lineno): comments must not mention ALLOWED_FORMATS (read-only drift rule): $(strip(raw))",
                )
            end
            if occursin(r"^ALLOWED_FORMATS=\(", line)
                def_count += 1
                if length(collect(eachmatch(r"ALLOWED_FORMATS", line))) != 1
                    error(
                        "scripts/dogfood.sh:$(lineno): definition line must mention ALLOWED_FORMATS only once: $(line)",
                    )
                end
                continue
            end
            for pat in write_patterns
                occursin(pat, line) && error(
                    "scripts/dogfood.sh:$(lineno): forbidden ALLOWED_FORMATS write on line (only the single ALLOWED_FORMATS=( definition and read-only \${ALLOWED_FORMATS[@]} / \${#ALLOWED_FORMATS[@]} expansions allowed): $(line)",
                )
            end
            remainder = replace(line, read_only => "")
            occursin("ALLOWED_FORMATS", remainder) && error(
                "scripts/dogfood.sh:$(lineno): every ALLOWED_FORMATS mention must be read-only \${ALLOWED_FORMATS[@]} or \${#ALLOWED_FORMATS[@]} (or the one definition line); comments mentioning the name are refused: $(line)",
            )
        end
        def_count == 1 ||
            error("scripts/dogfood.sh: expected exactly one ALLOWED_FORMATS=( definition, found $def_count")
        return nothing
    end

    @testset "ALLOWED_FORMATS in dogfood.sh matches OutputFormat wire names" begin
        _dogfood_forbid_extra_allowed_formats_assignments(_SOURCE_DOGFOOD)
        shell_fmts = _dogfood_allowed_formats_from_shell(_SOURCE_DOGFOOD)
        julia_fmts = sort(collect(AgentRuleLint.wire_name.(instances(AgentRuleLint.OutputFormat.T))))
        @test shell_fmts == julia_fmts || error(
            "ALLOWED_FORMATS in scripts/dogfood.sh ($(join(shell_fmts, ", "))) " *
                "!= OutputFormat wire names ($(join(julia_fmts, ", "))) " *
                "(sorted lists compared element-wise; duplicates fail separately)",
        )
    end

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
                  if [[ "${STUB_FAIL_VERSION:-}" == "1" ]]; then
                    echo "stub: version probe failed" >&2
                    exit 1
                  fi
                  echo "julia version 1.13.4"
                  exit 0
                fi
                if [[ "$*" == *"-m AgentRuleLint --help"* ]] || [[ "$*" == *"-m AgentRuleLint"*" --help"* ]]; then
                  echo "  --dogfood-excludes            Apply dogfood.exclude_globs from config (scripts/dogfood.sh only)"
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
                approval_by_review=0
                while (($#)); do
                  case "$1" in
                    --format) fmt="$2"; shift 2 ;;
                    --diff) diff_arg="$2"; shift 2 ;;
                    --config-from) cfg_arg="$2"; shift 2 ;;
                    --output) out_arg="$2"; shift 2 ;;
                    --approval-by-review) approval_by_review=1; shift ;;
                    --dogfood-excludes) shift ;;
                    *) shift ;;
                  esac
                done
                [[ -n "${fmt}" ]] || { echo "stub: missing --format" >&2; exit 125; }
                if [[ -z "${diff_arg}" ]]; then
                  echo "stub: missing --diff" >&2
                  exit 125
                fi
                if [[ -z "${DOGFOOD_STUB_EXPECT_DIFF:-}" ]]; then
                  echo "stub: --diff passed but DOGFOOD_STUB_EXPECT_DIFF unset" >&2
                  exit 125
                fi
                [[ "${diff_arg}" == "${DOGFOOD_STUB_EXPECT_DIFF}" ]] || {
                  echo "stub: --diff expected ${DOGFOOD_STUB_EXPECT_DIFF}, got ${diff_arg}" >&2
                  exit 125
                }
                if [[ -z "${cfg_arg}" ]]; then
                  echo "stub: missing --config-from" >&2
                  exit 125
                fi
                if [[ -z "${DOGFOOD_STUB_EXPECT_CONFIG_FROM:-}" ]]; then
                  echo "stub: --config-from passed but DOGFOOD_STUB_EXPECT_CONFIG_FROM unset" >&2
                  exit 125
                fi
                [[ "${cfg_arg}" == "${DOGFOOD_STUB_EXPECT_CONFIG_FROM}" ]] || {
                  echo "stub: --config-from expected ${DOGFOOD_STUB_EXPECT_CONFIG_FROM}, got ${cfg_arg}" >&2
                  exit 125
                }
                if [[ "${fmt}" == "human" ]]; then
                  scenario="${STUB_REVIEW_SCENARIO:-}"
                  if [[ "${scenario}" == "protected_dogfood_worktree" ]]; then
                    repo_pwd="$(pwd)"
                    if [[ -n "${DOGFOOD_ROOT:-}" ]]; then
                      repo_pwd="${DOGFOOD_ROOT}"
                    fi
                    git -C "${repo_pwd}" rev-parse --is-inside-work-tree >/dev/null 2>&1 \
                      || { echo "stub: protected_dogfood_worktree needs git repo" >&2; exit 125; }
                    if git -C "${repo_pwd}" diff --quiet "${diff_arg}" HEAD -- scripts/dogfood.sh 2>/dev/null; then
                      printf 'Summary: 0 violations across 0 rules — PASSED (exit 0)\n'
                      exit 0
                    fi
                    if git -C "${repo_pwd}" diff --quiet HEAD -- scripts/dogfood.sh; then
                      printf 'protected-paths  scripts/dogfood.sh:1  protected path changed\n'
                      printf 'Summary: 1 violations across 1 rules — FAILED (exit 1)\n'
                      exit 1
                    fi
                    printf 'Summary: 0 violations across 0 rules — PASSED (exit 0)\n'
                    exit 0
                  fi
                  if [[ "${scenario}" == "protected_only" ]]; then
                    if [[ "${approval_by_review}" -eq 1 ]]; then
                      printf 'Needs human approval (1 findings, excluded from exit):\n'
                      printf 'Summary: 0 violations across 0 rules — PASSED (exit 0)\n'
                      exit 0
                    fi
                    printf 'Summary: 1 violations across 1 rules — FAILED (exit 1)\n'
                    exit 1
                  fi
                  if [[ "${scenario}" == "protected_plus_mustfix" ]]; then
                    if [[ "${approval_by_review}" -eq 1 ]]; then
                      printf 'Needs human approval (1 findings, excluded from exit):\n'
                      printf 'Summary: 1 violations across 1 rules — FAILED (exit 1)\n'
                      exit 1
                    fi
                  fi
                  if [[ "${scenario}" == "analysis_incomplete" ]]; then
                    if [[ "${approval_by_review}" -eq 1 ]]; then
                      printf 'analysis-incomplete\n'
                      printf 'Summary: 1 violations across 1 rules — FAILED (exit 1)\n'
                      exit 1
                    fi
                  fi
                  exit_code="${STUB_HUMAN_EXIT:-${STUB_EXIT:-0}}"
                  line="${STUB_HUMAN_LINE:-ok}"
                  if [[ -n "${STUB_HUMAN_STDERR:-}" ]]; then
                    printf '%s\n' "${STUB_HUMAN_STDERR}" >&2
                  fi
                  printf '%s\n' "${line}"
                  exit "${exit_code}"
                fi
                if [[ "${fmt}" == "json" ]]; then
                  [[ -n "${out_arg}" ]] || { echo "missing --output" >&2; exit 125; }
                  printf '' > "${out_arg}"
                  : > "${out_arg%.jsonl}.stderr" 2>/dev/null || true
                  exit_code="${STUB_JSON_EXIT:-${STUB_EXIT:-0}}"
                  exit "${exit_code}"
                fi
                printf 'fmt-%s\n' "${fmt}"
                exit_code="${STUB_EXTRA_FMT_EXIT:-${STUB_EXIT:-0}}"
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

    function _repo_with_dogfood_pr_edit()
        dir = mktempdir()
        init_git_repo!(dir)
        mkpath(joinpath(dir, "scripts"))
        dogfood_path = joinpath(dir, "scripts", "dogfood.sh")
        cp(_SOURCE_DOGFOOD, dogfood_path)
        chmod(dogfood_path, 0o755)
        write(joinpath(dir, "Project.toml"), "name = \"StubPkg\"\nversion = \"0.0.1\"\n")
        write(joinpath(dir, "src.jl"), "v = 1\n")
        git_commit_all!(dir, "base")
        run_git_cmd(dir, "branch", _BASE_REF, "HEAD"; cwd = dir)
        open(dogfood_path, "a") do io
            println(io, "# DOGFOOD_PR_EDIT_MARKER")
        end
        git_commit_all!(dir, "pr-edit-dogfood")
        base_script = git_read(dir, "show", "$(_BASE_REF):scripts/dogfood.sh")
        return dir, base_script
    end

    function _unrelated_base_repo()
        dir = mktempdir()
        init_git_repo!(dir)
        mkpath(joinpath(dir, "scripts"))
        cp(_SOURCE_DOGFOOD, joinpath(dir, "scripts", "dogfood.sh"))
        chmod(joinpath(dir, "scripts", "dogfood.sh"), 0o755)
        write(joinpath(dir, "Project.toml"), "name = \"StubPkg\"\nversion = \"0.0.1\"\n")
        write(joinpath(dir, "base.jl"), "v = 1\n")
        git_commit_all!(dir, "orphan-base")
        run_git_cmd(dir, "branch", _BASE_REF, "HEAD"; cwd = dir)
        run_git_cmd(dir, "checkout", "--orphan", "head"; cwd = dir)
        write(joinpath(dir, "head.jl"), "v = 2\n")
        git_commit_all!(dir, "orphan-head")
        return dir
    end

    function _install_fake_jq_fail!()
        bindir = mktempdir()
        write(
            joinpath(bindir, "jq"),
            "#!/usr/bin/env bash\necho \"fake jq\" >&2\nexit 1\n",
        )
        chmod(joinpath(bindir, "jq"), 0o755)
        return bindir
    end

    function _merge_base(repo::AbstractString)
        return strip(git_read(repo, "merge-base", _BASE_REF, "HEAD"))
    end

    function _merge_base_if_any(repo::AbstractString)
        cmd = `git -C $(abspath(String(repo))) merge-base $(_BASE_REF) HEAD`
        stdout = IOBuffer()
        proc = run(ignorestatus(pipeline(cmd; stdout)), wait = true)
        return proc.exitcode == 0 ? strip(String(take!(stdout))) : ""
    end

    function _install_fake_julia_bin()
        bindir = mktempdir()
        _write_fake_julia!(joinpath(bindir, "julia"))
        return bindir
    end

    function _install_julia_shim_bin()
        bindir = _install_fake_julia_bin()
        shim = joinpath(bindir, "dogfood-shim")
        open(shim, "w") do io
            write(
                io,
                raw"""#!/usr/bin/env bash
                set -euo pipefail
                if [[ -n "${DOGFOOD_JULIA_ASSERT_LOG:-}" ]]; then
                  printf '%s\n' "$*" >> "${DOGFOOD_JULIA_ASSERT_LOG}"
                fi
                [[ "${1:-}" == "+1.13" ]] || {
                  echo "dogfood-shim: expected +1.13 as first argument" >&2
                  exit 125
                }
                shift
                exec "$(dirname "$0")/julia" "$@"
                """,
            )
        end
        chmod(shim, 0o755)
        return bindir
    end

    function _bash32_executable()
        path = "/bin/bash"
        isfile(path) || return nothing
        stdout = IOBuffer()
        proc = run(
            ignorestatus(pipeline(Cmd([path, "--version"]); stdout)),
            wait = true,
        )
        proc.exitcode == 0 || return nothing
        ver = String(take!(stdout))
        return occursin(r"version 3\.[0-2][0-9.]*", ver) ? path : nothing
    end

    function _run_dogfood(
            repo::AbstractString,
            fake_julia_dir::AbstractString;
            output_dir = nothing,
            extra_env = Pair{String, String}[],
            noclobber = false,
            assert_log = nothing,
            formats = "human,json",
            jq_fail_dir = nothing,
            bash_executable = "bash",
            script_path = nothing,
            run_dir = nothing,
        )
        repo = abspath(String(repo))
        script =
            script_path === nothing ? joinpath(repo, "scripts", "dogfood.sh") :
            abspath(String(script_path))
        subprocess_dir = run_dir === nothing ? repo : abspath(String(run_dir))
        out_arg = output_dir === nothing ? "" : abspath(String(output_dir))
        mb = _merge_base_if_any(repo)
        args = String[_BASE_REF]
        if out_arg != ""
            push!(args, out_arg, formats)
        else
            push!(args, formats)
        end
        argv = String[String(bash_executable)]
        if noclobber
            push!(argv, "-o", "noclobber")
        end
        push!(argv, "--", script)
        append!(argv, args)
        cmd = Cmd(argv)
        jq_prefix = jq_fail_dir === nothing ? "" : "$(abspath(String(jq_fail_dir))):"
        env_pairs = Pair{String, Union{String, Nothing}}[
            "PATH" => "$(jq_prefix)$(fake_julia_dir):$(get(ENV, "PATH", ""))",
            "HOME" => nothing,
            "GIT_CONFIG_GLOBAL" => nothing,
            "GIT_CONFIG_NOSYSTEM" => nothing,
            "DOGFOOD_STUB_ASSERT_LOG" => assert_log === nothing ? nothing : String(assert_log),
            "DOGFOOD_STUB_EXPECT_DIFF" => mb == "" ? nothing : mb,
            "DOGFOOD_STUB_EXPECT_CONFIG_FROM" => _BASE_REF,
            "STUB_HUMAN_EXIT" => nothing,
            "STUB_JSON_EXIT" => nothing,
            "STUB_EXTRA_FMT_EXIT" => nothing,
            "STUB_HUMAN_LINE" => nothing,
            "STUB_HUMAN_STDERR" => nothing,
            "STUB_FAIL_INSTANTIATE" => nothing,
            "STUB_EXIT" => nothing,
            "STUB_REVIEW_SCENARIO" => nothing,
            "DOGFOOD_APPROVAL_BY_REVIEW" => nothing,
            "DOGFOOD_JULIA" => nothing,
            "DOGFOOD_ROOT" => nothing,
        ]
        for (k, v) in extra_env
            env_pairs = [p for p in env_pairs if first(p) != k]
            push!(env_pairs, k => v)
        end
        stdout = IOBuffer()
        stderr = IOBuffer()
        proc = _dogfood_run_subprocess(cmd, subprocess_dir, env_pairs; stdout, stderr)
        wt_lines = split(strip(git_read(repo, "worktree", "list")), '\n')
        wt_count = count(!isempty, wt_lines)
        out_str = String(take!(stdout))
        err_str = String(take!(stderr))
        meta = if output_dir !== nothing && isfile(joinpath(String(output_dir), "meta.json"))
            raw = read(joinpath(String(output_dir), "meta.json"), String)
            isempty(strip(raw)) ? nothing : JSON.parse(raw)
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

    @testset "refuses existing output artifacts in caller dir" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        out = mktempdir()
        try
            write(joinpath(out, "json.stderr"), "")
            proc, _stdout, stderr, _out, wt, _meta = _run_dogfood(
                repo,
                bindir;
                output_dir = out,
            )
            @test proc.exitcode == 125
            @test occursin("json.stderr", stderr)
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
        path_before = get(ENV, "PATH", "")
        home_before = haskey(ENV, "HOME")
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
            @test get(ENV, "PATH", "") == path_before
            @test haskey(ENV, "HOME") == home_before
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

    @testset "stub fails closed when EXPECT config-from unset" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        out = mktempdir()
        try
            script = joinpath(repo, "scripts", "dogfood.sh")
            cmd = `bash $script $_BASE_REF $out human,json`
            stdout = IOBuffer()
            stderr = IOBuffer()
            proc = _dogfood_run_subprocess(
                cmd,
                repo,
                [
                    "PATH" => "$(bindir):$(get(ENV, "PATH", ""))",
                    "DOGFOOD_STUB_EXPECT_DIFF" => _merge_base(repo),
                    "DOGFOOD_STUB_EXPECT_CONFIG_FROM" => nothing,
                    "HOME" => nothing,
                    "GIT_CONFIG_GLOBAL" => nothing,
                    "GIT_CONFIG_NOSYSTEM" => nothing,
                ];
                stdout,
                stderr,
            )
            combined = String(take!(stdout)) * String(take!(stderr))
            @test proc.exitcode == 125
            @test occursin("DOGFOOD_STUB_EXPECT_CONFIG_FROM unset", combined)
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "stub fails closed when EXPECT diff unset" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        out = mktempdir()
        try
            script = joinpath(repo, "scripts", "dogfood.sh")
            cmd = `bash $script $_BASE_REF $out human,json`
            stdout = IOBuffer()
            stderr = IOBuffer()
            proc = _dogfood_run_subprocess(
                cmd,
                repo,
                [
                    "PATH" => "$(bindir):$(get(ENV, "PATH", ""))",
                    "DOGFOOD_STUB_EXPECT_DIFF" => nothing,
                    "DOGFOOD_STUB_EXPECT_CONFIG_FROM" => _BASE_REF,
                    "HOME" => nothing,
                    "GIT_CONFIG_GLOBAL" => nothing,
                    "GIT_CONFIG_NOSYSTEM" => nothing,
                ];
                stdout,
                stderr,
            )
            combined = String(take!(stdout)) * String(take!(stderr))
            @test proc.exitcode == 125
            @test occursin("DOGFOOD_STUB_EXPECT_DIFF unset", combined)
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "stub enforces --diff and --config-from per check (via fake julia)" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        out = mktempdir()
        mb = _merge_base(repo)
        try
            proc, _stdout, _stderr, _out, _wt, meta = _run_dogfood(repo, bindir; output_dir = out)
            @test proc.exitcode == 0
            @test meta !== nothing
            @test meta["merge_base_sha"] == mb
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "no merge-base exits 125" begin
        repo = _unrelated_base_repo()
        bindir = _install_fake_julia_bin()
        out = mktempdir()
        try
            proc, _stdout, stderr, _out, wt, _meta = _run_dogfood(
                repo,
                bindir;
                output_dir = out,
            )
            @test proc.exitcode == 125
            @test occursin("no merge-base", stderr)
            @test wt == 1
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "jq meta.json write failure exits 125" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        jqdir = _install_fake_jq_fail!()
        out = mktempdir()
        try
            proc, _stdout, stderr, _out, wt, _meta = _run_dogfood(
                repo,
                bindir;
                output_dir = out,
                jq_fail_dir = jqdir,
            )
            @test proc.exitcode == 125
            @test occursin("meta.json", stderr)
            @test wt == 1
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
            rm(jqdir; force = true, recursive = true)
        end
    end

    @testset "human stderr is captured in human.log" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        out = mktempdir()
        marker = "DOGFOOD_STDERR_MARKER_UNIQUE"
        try
            proc, _stdout, _stderr, _out, _wt, _meta = _run_dogfood(
                repo,
                bindir;
                output_dir = out,
                extra_env = ["STUB_HUMAN_STDERR" => marker],
            )
            @test proc.exitcode == 0
            logged = read(joinpath(out, "human.log"), String)
            @test occursin(marker, logged)
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "two-arg form rejects existing directory name as FORMATS" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        scripts_dir = joinpath(repo, "scripts")
        try
            stderr = IOBuffer()
            proc, _stdout, err, _out, _wt, _meta = _run_dogfood(
                repo,
                bindir;
                formats = "scripts",
            )
            @test proc.exitcode == 125
            @test occursin("unknown format", err)
            @test !isfile(joinpath(scripts_dir, "human.log"))
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "two-arg path-like unknown FORMATS exits 125" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        try
            proc, _stdout, stderr, _out, _wt, _meta = _run_dogfood(
                repo,
                bindir;
                formats = "scripts/extra",
            )
            @test proc.exitcode == 125
            @test occursin("unknown format", stderr)
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "two-arg human,json uses mktemp dir not scripts" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        scripts_dir = joinpath(repo, "scripts")
        try
            proc, stdout, _stderr, _out, _wt, _meta = _run_dogfood(
                repo,
                bindir;
                formats = "human,json",
            )
            @test proc.exitcode == 0
            dir = _parse_dogfood_dir(stdout)
            @test dir !== nothing
            @test dir != abspath(scripts_dir)
            @test !isfile(joinpath(scripts_dir, "human.log"))
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "DOGFOOD_JULIA selects interpreter argv" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        fake = joinpath(bindir, "julia")
        out = mktempdir()
        try
            proc, _stdout, _stderr, _out, _wt, meta = _run_dogfood(
                repo,
                bindir;
                output_dir = out,
                extra_env = [
                    "DOGFOOD_JULIA" => fake,
                    "PATH" => get(ENV, "PATH", ""),
                ],
            )
            @test proc.exitcode == 0
            @test meta !== nothing
            @test meta["julia_command"] == fake
            @test occursin("1.13.4", meta["julia_version_raw"])
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "empty FORMATS two-arg exits 125" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        try
            proc, _stdout, stderr, _out, _wt, _meta = _run_dogfood(
                repo,
                bindir;
                formats = "",
            )
            @test proc.exitcode == 125
            @test occursin("FORMATS is empty", stderr)
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "empty FORMATS three-arg exits 125 before mkdir side effects" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        victim = joinpath(repo, "scripts", "FORMATS_VICTIM_DIR")
        try
            proc, _stdout, stderr, _out, _wt, _meta = _run_dogfood(
                repo,
                bindir;
                output_dir = victim,
                formats = "",
            )
            @test proc.exitcode == 125
            @test occursin("FORMATS is empty", stderr)
            @test !isdir(victim)
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "too many arguments exits 125" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        out = mktempdir()
        try
            script = joinpath(repo, "scripts", "dogfood.sh")
            cmd = `bash $script $_BASE_REF $out human,json extra-arg`
            stderr = IOBuffer()
            proc = _dogfood_run_subprocess(
                cmd,
                repo,
                [
                    "PATH" => "$(bindir):$(get(ENV, "PATH", ""))",
                    "HOME" => nothing,
                    "GIT_CONFIG_GLOBAL" => nothing,
                    "GIT_CONFIG_NOSYSTEM" => nothing,
                ];
                stdout = IOBuffer(),
                stderr,
            )
            err = String(take!(stderr))
            @test proc.exitcode == 125
            @test occursin("too many arguments", err)
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "duplicate FORMATS exits 125" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        try
            proc, _stdout, stderr, _out, _wt, _meta = _run_dogfood(
                repo,
                bindir;
                formats = "human,human",
            )
            @test proc.exitcode == 125
            @test occursin("duplicate format", stderr)
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "unknown FORMATS stderr lists definition-order allowed wire names" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        allowed_csv = join(
            _dogfood_allowed_formats_message_order(_SOURCE_DOGFOOD),
            ", ",
        )
        try
            proc, _stdout, stderr, _out, _wt, _meta = _run_dogfood(
                repo,
                bindir;
                formats = "bogusfmt-round8",
            )
            @test proc.exitcode == 125
            needle = "unknown format in FORMATS: bogusfmt-round8 (allowed: $(allowed_csv))"
            @test occursin(needle, stderr)
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "DOGFOOD_JULIA whitespace split passes channel to shim" begin
        repo = _two_commit_repo()
        bindir = _install_julia_shim_bin()
        shim = joinpath(bindir, "dogfood-shim")
        out = mktempdir()
        argv_log = joinpath(out, "julia-argv.log")
        try
            proc, _stdout, _stderr, _out, _wt, meta = _run_dogfood(
                repo,
                bindir;
                output_dir = out,
                extra_env = [
                    "DOGFOOD_JULIA" => "$shim +1.13",
                    "DOGFOOD_JULIA_ASSERT_LOG" => argv_log,
                    "PATH" => "$(bindir):$(get(ENV, "PATH", ""))",
                ],
            )
            @test proc.exitcode == 0
            @test meta !== nothing
            @test meta["julia_command"] == "$shim +1.13"
            logged = read(argv_log, String)
            @test occursin("+1.13", logged)
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "julia --version failure exits 125" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        try
            proc, _stdout, stderr, _out, _wt, _meta = _run_dogfood(
                repo,
                bindir;
                extra_env = ["STUB_FAIL_VERSION" => "1"],
            )
            @test proc.exitcode == 125
            @test occursin("--version failed", stderr)
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "DOGFOOD_JULIA newline exits 125" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        try
            proc, _stdout, stderr, _out, _wt, _meta = _run_dogfood(
                repo,
                bindir;
                extra_env = ["DOGFOOD_JULIA" => "julia\n+nope"],
            )
            @test proc.exitcode == 125
            @test occursin("must not contain a newline", stderr)
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "stub rejects check missing --diff" begin
        bindir = _install_fake_julia_bin()
        fake = joinpath(bindir, "julia")
        try
            stderr = IOBuffer()
            proc = _dogfood_run_subprocess(
                `$fake --startup-file=no -m AgentRuleLint check --config-from origin/main --format human`,
                pwd(),
                [
                    "PATH" => "$(bindir):$(get(ENV, "PATH", ""))",
                    "DOGFOOD_STUB_EXPECT_DIFF" => "abc",
                    "DOGFOOD_STUB_EXPECT_CONFIG_FROM" => "origin/main",
                ];
                stdout = IOBuffer(),
                stderr,
            )
            err = String(take!(stderr))
            @test proc.exitcode == 125
            @test occursin("missing --diff", err)
        finally
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "stub rejects check missing --config-from" begin
        bindir = _install_fake_julia_bin()
        fake = joinpath(bindir, "julia")
        try
            stderr = IOBuffer()
            proc = _dogfood_run_subprocess(
                `$fake --startup-file=no -m AgentRuleLint check --diff abc --format human`,
                pwd(),
                [
                    "PATH" => "$(bindir):$(get(ENV, "PATH", ""))",
                    "DOGFOOD_STUB_EXPECT_DIFF" => "abc",
                    "DOGFOOD_STUB_EXPECT_CONFIG_FROM" => "origin/main",
                ];
                stdout = IOBuffer(),
                stderr,
            )
            err = String(take!(stderr))
            @test proc.exitcode == 125
            @test occursin("missing --config-from", err)
        finally
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "missing DOGFOOD_JULIA command exits 125" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        try
            proc, _stdout, stderr, _out, _wt, _meta = _run_dogfood(
                repo,
                bindir;
                extra_env = [
                    "DOGFOOD_JULIA" => "/nonexistent/dogfood-julia-missing",
                    "PATH" => "/usr/bin:/bin",
                ],
            )
            @test proc.exitcode == 125
            @test occursin("not found", stderr)
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "dogfood.sh applies json_exit when human is zero" begin
        body = read(_SOURCE_DOGFOOD, String)
        @test occursin(raw"json_exit=$?", body)
        @test occursin("[[ \"\${json_exit}\" -ne 0 ]]", body)
        @test occursin("process_exit=\"\${json_exit}\"", body)
    end

    @testset "extra format exit 1 propagates when human is 0" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        out = mktempdir()
        try
            proc, stdout, _stderr, _out, _wt, _meta = _run_dogfood(
                repo,
                bindir;
                output_dir = out,
                formats = "human,json",
                extra_env = ["STUB_JSON_EXIT" => "1"],
            )
            @test proc.exitcode == 1
            @test occursin("dogfood: exit=0", stdout)
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "human non-zero is not masked by higher json exit" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        out = mktempdir()
        try
            proc, stdout, _stderr, _out, _wt, _meta = _run_dogfood(
                repo,
                bindir;
                output_dir = out,
                extra_env = ["STUB_HUMAN_EXIT" => "2", "STUB_JSON_EXIT" => "3"],
            )
            @test proc.exitcode == 2
            @test occursin("dogfood: exit=2", stdout)
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    # Static audit in test_dogfood_bash_array_guard.jl covers Linux CI; runtime check on macOS bash 3.2.
    @testset "bash 3.2 set -u unset DOGFOOD_APPROVAL_BY_REVIEW" begin
        bash32 = _bash32_executable()
        if bash32 === nothing
            @test_skip "bash 3.2 at /bin/bash not on this host (e.g. Linux CI); see test_dogfood_bash_array_guard.jl"
        else
            repo = _two_commit_repo()
            bindir = _install_fake_julia_bin()
            out = mktempdir()
            try
                proc, _stdout, _stderr, _out, _wt, _meta = _run_dogfood(
                    repo,
                    bindir;
                    output_dir = out,
                    bash_executable = bash32,
                )
                @test proc.exitcode == 0
            finally
                rm(repo; force = true, recursive = true)
                rm(bindir; force = true, recursive = true)
            end
        end
    end

    @testset "DOGFOOD_APPROVAL_BY_REVIEW unset passes no approval flag" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        out = mktempdir()
        assert_log = joinpath(out, "assert.log")
        try
            proc, _stdout, _stderr, _out, _wt, meta = _run_dogfood(
                repo,
                bindir;
                output_dir = out,
                assert_log,
            )
            @test proc.exitcode == 0
            @test meta !== nothing
            @test meta["approval_by_review"] == false
            log = read(assert_log, String)
            @test !occursin("--approval-by-review", log)
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "DOGFOOD_APPROVAL_BY_REVIEW 1 passes flag to every check" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        out = mktempdir()
        assert_log = joinpath(out, "assert.log")
        try
            proc, _stdout, _stderr, _out, _wt, meta = _run_dogfood(
                repo,
                bindir;
                output_dir = out,
                assert_log,
                extra_env = ["DOGFOOD_APPROVAL_BY_REVIEW" => "1"],
            )
            @test proc.exitcode == 0
            log = read(assert_log, String)
            @test count("--approval-by-review", log) >= 2
            @test meta !== nothing
            @test meta["approval_by_review"] == true
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "DOGFOOD_APPROVAL_BY_REVIEW 1 protected-only exits 0 and review section" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        out = mktempdir()
        try
            proc, _stdout, _stderr, _out, _wt, meta = _run_dogfood(
                repo,
                bindir;
                output_dir = out,
                extra_env = [
                    "DOGFOOD_APPROVAL_BY_REVIEW" => "1",
                    "STUB_REVIEW_SCENARIO" => "protected_only",
                ],
            )
            @test proc.exitcode == 0
            @test meta !== nothing
            @test meta["human_exit_code"] == 0
            human = read(joinpath(out, "human.log"), String)
            @test occursin("Needs human approval", human)
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "DOGFOOD_APPROVAL_BY_REVIEW 1 with must-fix still exits 1" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        out = mktempdir()
        try
            proc, _stdout, _stderr, _out, _wt, meta = _run_dogfood(
                repo,
                bindir;
                output_dir = out,
                extra_env = [
                    "DOGFOOD_APPROVAL_BY_REVIEW" => "1",
                    "STUB_REVIEW_SCENARIO" => "protected_plus_mustfix",
                ],
            )
            @test proc.exitcode == 1
            @test meta !== nothing
            @test meta["human_exit_code"] == 1
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "DOGFOOD_APPROVAL_BY_REVIEW 1 analysis-incomplete still fails" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        out = mktempdir()
        try
            proc, _stdout, _stderr, _out, _wt, meta = _run_dogfood(
                repo,
                bindir;
                output_dir = out,
                extra_env = [
                    "DOGFOOD_APPROVAL_BY_REVIEW" => "1",
                    "STUB_REVIEW_SCENARIO" => "analysis_incomplete",
                ],
            )
            @test proc.exitcode == 1
            @test meta !== nothing
            @test meta["human_exit_code"] == 1
            human = read(joinpath(out, "human.log"), String)
            @test occursin("analysis-incomplete", human)
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "invalid DOGFOOD_APPROVAL_BY_REVIEW exits 2 before checks" begin
        repo = _two_commit_repo()
        bindir = _install_fake_julia_bin()
        out = mktempdir()
        assert_log = joinpath(out, "assert.log")
        try
            proc, _stdout, stderr, _out, _wt, _meta = _run_dogfood(
                repo,
                bindir;
                output_dir = out,
                assert_log,
                extra_env = ["DOGFOOD_APPROVAL_BY_REVIEW" => "true"],
            )
            @test proc.exitcode == 2
            @test occursin("DOGFOOD_APPROVAL_BY_REVIEW", stderr)
            log = read(assert_log, String)
            @test !occursin("AgentRuleLint check", log)
        finally
            rm(repo; force = true, recursive = true)
            rm(bindir; force = true, recursive = true)
        end
    end

    @testset "DOGFOOD_ROOT" begin
        @testset "protected-paths on scripts/dogfood.sh: #206 layout vs DOGFOOD_ROOT (#230)" begin
            repo, base_script = _repo_with_dogfood_pr_edit()
            bindir = _install_fake_julia_bin()
            out_old = mktempdir()
            ext_parent = mktempdir()
            external = joinpath(ext_parent, "dogfood-base.sh")
            out_new = mktempdir()
            try
                write(external, base_script)
                chmod(external, 0o755)
                proc_new, _stdout_new, stderr_new, _out_new, wt_new, meta_new = _run_dogfood(
                    repo,
                    bindir;
                    output_dir = out_new,
                    script_path = external,
                    run_dir = ext_parent,
                    extra_env = [
                        "DOGFOOD_ROOT" => repo,
                        "STUB_REVIEW_SCENARIO" => "protected_dogfood_worktree",
                    ],
                )
                human_new = read(joinpath(out_new, "human.log"), String)
                @test proc_new.exitcode == 1
                @test occursin("scripts/dogfood.sh", human_new)
                @test meta_new !== nothing
                @test meta_new["root"] == repo
                @test occursin("dogfood: root=$(repo)", stderr_new)
                status = strip(git_read(repo, "status", "--porcelain"))
                @test isempty(status)
                @test wt_new == 1

                write(joinpath(repo, "scripts", "dogfood.sh"), base_script)
                chmod(joinpath(repo, "scripts", "dogfood.sh"), 0o755)
                proc_old, _stdout_old, _stderr_old, _out_old, _wt_old, _meta_old = _run_dogfood(
                    repo,
                    bindir;
                    output_dir = out_old,
                    extra_env = ["STUB_REVIEW_SCENARIO" => "protected_dogfood_worktree"],
                )
                human_old = read(joinpath(out_old, "human.log"), String)
                @test proc_old.exitcode == 0
                @test !occursin("scripts/dogfood.sh", human_old)
            finally
                rm(repo; force = true, recursive = true)
                rm(bindir; force = true, recursive = true)
                rm(ext_parent; force = true, recursive = true)
            end
        end

        @testset "unset DOGFOOD_ROOT leaves meta without root field" begin
            repo = _two_commit_repo()
            bindir = _install_fake_julia_bin()
            out = mktempdir()
            try
                proc, _stdout, stderr, _out, _wt, meta = _run_dogfood(
                    repo,
                    bindir;
                    output_dir = out,
                )
                @test proc.exitcode == 0
                @test meta !== nothing
                @test !haskey(meta, "root")
                @test !occursin("dogfood: root=", stderr)
            finally
                rm(repo; force = true, recursive = true)
                rm(bindir; force = true, recursive = true)
            end
        end

        @testset "invalid DOGFOOD_ROOT exits 2 before checks" begin
            repo = _two_commit_repo()
            bindir = _install_fake_julia_bin()
            non_repo = mktempdir()
            missing_dir = joinpath(mktempdir(), "dogfood-root-missing-subdir")
            assert_log = joinpath(mktempdir(), "assert.log")
            cases = String["relative/path", missing_dir, non_repo]
            try
                for val in cases
                    proc, _stdout, stderr, _out, _wt, meta = _run_dogfood(
                        repo,
                        bindir;
                        output_dir = mktempdir(),
                        assert_log,
                        extra_env = ["DOGFOOD_ROOT" => val],
                    )
                    @test proc.exitcode == 2
                    @test occursin("DOGFOOD_ROOT", stderr)
                    @test meta === nothing
                    log = isfile(assert_log) ? read(assert_log, String) : ""
                    @test !occursin("AgentRuleLint check", log)
                end
            finally
                rm(repo; force = true, recursive = true)
                rm(bindir; force = true, recursive = true)
                rm(non_repo; force = true, recursive = true)
            end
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
            mb = _merge_base(repo)
            _dogfood_run_subprocess(
                cmd,
                repo,
                [
                    "PATH" => "$(bindir):$(get(ENV, "PATH", ""))",
                    "DOGFOOD_STUB_ASSERT_LOG" => assert_log,
                    "DOGFOOD_STUB_EXPECT_DIFF" => mb,
                    "DOGFOOD_STUB_EXPECT_CONFIG_FROM" => _BASE_REF,
                    "HOME" => nothing,
                    "GIT_CONFIG_GLOBAL" => nothing,
                    "GIT_CONFIG_NOSYSTEM" => nothing,
                ];
                stdout = IOBuffer(),
                stderr = IOBuffer(),
            )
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

    @testset "DOGFOOD_LINTER_REF head" begin
        @testset "uses HEAD config-from and no base linter worktree" begin
            repo = _two_commit_repo()
            bindir = _install_fake_julia_bin()
            out = mktempdir()
            try
                wt_before = count(!isempty, split(strip(git_read(repo, "worktree", "list")), '\n'))
                proc, _stdout, _stderr, _out, wt_after, meta = _run_dogfood(
                    repo,
                    bindir;
                    output_dir = out,
                    extra_env = [
                        "DOGFOOD_LINTER_REF" => "head",
                        "DOGFOOD_STUB_EXPECT_CONFIG_FROM" => "HEAD",
                    ],
                )
                @test proc.exitcode == 0
                @test wt_after == wt_before
                @test meta !== nothing
                @test meta["linter_ref"] == "head"
            finally
                rm(repo; force = true, recursive = true)
                rm(bindir; force = true, recursive = true)
            end
        end

        @testset "invalid value exits 2 before checks" begin
            repo = _two_commit_repo()
            bindir = _install_fake_julia_bin()
            out = mktempdir()
            assert_log = joinpath(out, "assert.log")
            try
                proc, _stdout, stderr, _out, _wt, _meta = _run_dogfood(
                    repo,
                    bindir;
                    output_dir = out,
                    assert_log,
                    extra_env = ["DOGFOOD_LINTER_REF" => "workspace"],
                )
                @test proc.exitcode == 2
                @test occursin("DOGFOOD_LINTER_REF", stderr)
                log = read(assert_log, String)
                @test !occursin("AgentRuleLint check", log)
            finally
                rm(repo; force = true, recursive = true)
                rm(bindir; force = true, recursive = true)
            end
        end
    end

end
