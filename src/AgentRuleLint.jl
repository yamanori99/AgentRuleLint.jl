module AgentRuleLint

using Git
using JuliaSyntax
using PrecompileTools
using StyledStrings
using TOML
using SHA
const AGENTRULELINT_VERSION = pkgversion(@__MODULE__)
const JULIASYNTAX_LOADED_VERSION_STRING = string(pkgversion(JuliaSyntax))

include("enums.jl")
include("types.jl")
include("platform.jl")
include("fingerprints.jl")
include("path_glob.jl")
include("syntax/SyntaxAdapter.jl")
include("git.jl")
include("file_set.jl")
include("config_keys.jl")
include("agent_instructions_preset.jl")
include("config.jl")
include("diff.jl")
include("user_paths.jl")
include("ratchet.jl")
include("expect.jl")
include("rules/common.jl")
include("rules/project_rules.jl")
include("rules/builtin_rules.jl")
include("presets.jl")
include("rules/registry.jl")
include("exit_severity.jl")
include("review_findings.jl")
include("runner.jl")
include("format/records.jl")
include("format/json.jl")
include("format/width.jl")
include("format/escape.jl")
include("format/snippet.jl")
include("format/common.jl")
include("format/grouping.jl")
include("format/human.jl")
include("format/report.jl")
include("format/explain_list.jl")
include("schema.jl")
include("run_log.jl")

const _CHECK_BOOL_KWS = (:approval_by_review, :worktree_config)

function _require_check_bool_kw(kwargs, name::Symbol)
    name in keys(kwargs) || return
    raw = kwargs[name]
    raw isa Bool ||
        throw(ConfigError("$name must be true or false (got $(repr(raw)))"))
    return nothing
end

function _normalize_check_inputs!(kwargs)
    for sym in _CHECK_BOOL_KWS
        _require_check_bool_kw(kwargs, sym)
    end
    validate_policy_source_kwargs(;
        config_path = get(kwargs, :config_path, nothing),
        config_from = get(kwargs, :config_from, nothing),
        worktree_config = get(kwargs, :worktree_config, false),
    )
    nt = NamedTuple(kwargs)
    paths = get(kwargs, :paths, String[])
    if !isempty(paths)
        given = String[string(p) for p in paths]
        nt = merge(nt, (; user_paths_given = given, paths = normalize_path.(given)))
    end
    allow_raw = get(kwargs, :allow_paths, nothing)
    allow_raw === nothing && return nt
    diff_base = get(kwargs, :diff_base, nothing)
    if allow_raw isa Vector{Regex}
        validate_allow_paths_kw(allow_raw, diff_base)
        return nt
    elseif allow_raw isa AbstractVector
        strings = String[string(x) for x in allow_raw]
        regexes = compile_allow_path_globs(strings)
        validate_allow_paths_kw(regexes, diff_base)
        return merge(nt, (; allow_paths = regexes))
    end
    throw(ConfigError("allow_paths must be a vector of glob strings or compiled Regex values"))
end

"""
    check(root; kwargs...) -> CheckResult

Run the AgentRuleLint pipeline on `root`. Safe to call concurrently from multiple
threads or tasks: each invocation uses its own policy resolution and built-in
rule registry (no shared mutable linter state).
"""
function check(root::AbstractString; kwargs...)
    require_supported_platform!()
    try
        return run_check(root; kwargs...)
    catch err
        if err isa InterruptException
            rethrow()
        end
        is_fail_closed(err) && rethrow()
        bt = stacktrace(catch_backtrace())
        throw(InternalError(format_error(err), bt))
    end
end
public check

function _parse_diagnostic_width_cli(raw::AbstractString)
    s = strip(String(raw))
    m = match(r"^(\d+)$", s)
    m === nothing && throw(ArgumentError("--diagnostic-width requires a positive integer, got $(repr(raw))"))
    n = parse(Int, m.captures[1]::SubString)
    n <= 0 && throw(ArgumentError("--diagnostic-width must be positive, got $n"))
    return n
end

function _parse_cli_format(raw::AbstractString)
    throw_if_removed_agent_output_format!(raw, "for --format")
    try
        return parse_enum(OutputFormat.T, raw)
    catch err
        err isa ConfigError || rethrow()
        if occursin("was removed", err.msg)
            rethrow()
        end
        valid = join(wire_name.(instances(OutputFormat.T)), "|")
        throw(ArgumentError("unknown --format value '$raw' (expected $valid)"))
    end
end

function _parse_cli_args(cmd::String, rest::Vector{String})
    opts = Dict{Symbol, Any}(
        :format => nothing,
        :config_path => nothing,
        :config_from => nothing,
        :worktree_config => false,
        :diff_base => nothing,
        :diff_mode => false,
        :output => nothing,
        :paths => String[],
        :allow_paths => nothing,
        :write_ratchet => false,
        :exit_severity => nothing,
        :syntax_version => nothing,
        :diagnostic_width => nothing,
        :approval_by_review => false,
        :color => nothing,
        :list => false,
    )
    i = 1
    positional = String[]
    while i <= length(rest)
        a = rest[i]
        if a == "--format" && i + 1 <= length(rest)
            opts[:format] = _parse_cli_format(rest[i + 1])
            i += 2
            continue
        elseif startswith(a, "--format=")
            opts[:format] = _parse_cli_format(a[(length("--format=") + 1):end])
        elseif a == "--config" && i + 1 <= length(rest)
            opts[:config_path] = rest[i + 1]
            i += 2
            continue
        elseif a == "--config-from" && i + 1 <= length(rest)
            opts[:config_from] = rest[i + 1]
            i += 2
            continue
        elseif a == "--worktree-config"
            opts[:worktree_config] = true
            i += 1
            continue
        elseif a == "--diff"
            if i + 1 <= length(rest) && !startswith(rest[i + 1], "-")
                opts[:diff_base] = rest[i + 1]
                i += 2
            else
                opts[:diff_mode] = true
                i += 1
            end
            continue
        elseif a == "--output" && i + 1 <= length(rest)
            opts[:output] = rest[i + 1]
            i += 2
            continue
        elseif a == "--exit-severity"
            opts[:exit_severity] !== nothing &&
                throw(ArgumentError("duplicate --exit-severity"))
            if i + 1 > length(rest) || startswith(rest[i + 1], "-")
                throw(ArgumentError("--exit-severity requires a value (forbid|deny|warn)"))
            end
            opts[:exit_severity] = rest[i + 1]
            i += 2
            continue
        elseif startswith(a, "--exit-severity=")
            opts[:exit_severity] !== nothing &&
                throw(ArgumentError("duplicate --exit-severity"))
            opts[:exit_severity] = a[(length("--exit-severity=") + 1):end]
        elseif a == "--allow-paths" && i + 1 <= length(rest)
            opts[:allow_paths] !== nothing &&
                throw(ArgumentError("duplicate --allow-paths"))
            opts[:allow_paths] = parse_allow_paths_cli(rest[i + 1])
            i += 2
            continue
        elseif startswith(a, "--allow-paths=")
            opts[:allow_paths] !== nothing &&
                throw(ArgumentError("duplicate --allow-paths"))
            opts[:allow_paths] = parse_allow_paths_cli(a[(length("--allow-paths=") + 1):end])
        elseif a == "--syntax-version"
            opts[:syntax_version] !== nothing &&
                throw(ArgumentError("duplicate --syntax-version"))
            if i + 1 > length(rest) || startswith(rest[i + 1], "-")
                throw(ArgumentError("--syntax-version requires MAJOR.MINOR (e.g. 1.11)"))
            end
            opts[:syntax_version] = rest[i + 1]
            i += 2
            continue
        elseif startswith(a, "--syntax-version=")
            opts[:syntax_version] !== nothing &&
                throw(ArgumentError("duplicate --syntax-version"))
            opts[:syntax_version] = a[(length("--syntax-version=") + 1):end]
        elseif a == "--diagnostic-width"
            opts[:diagnostic_width] !== nothing &&
                throw(ArgumentError("duplicate --diagnostic-width"))
            if i + 1 > length(rest) || startswith(rest[i + 1], "-")
                throw(ArgumentError("--diagnostic-width requires a positive integer"))
            end
            opts[:diagnostic_width] = _parse_diagnostic_width_cli(rest[i + 1])
            i += 2
            continue
        elseif startswith(a, "--diagnostic-width=")
            opts[:diagnostic_width] !== nothing &&
                throw(ArgumentError("duplicate --diagnostic-width"))
            opts[:diagnostic_width] = _parse_diagnostic_width_cli(a[(length("--diagnostic-width=") + 1):end])
        elseif a == "--approval-by-review"
            opts[:approval_by_review] && throw(ArgumentError("duplicate --approval-by-review"))
            opts[:approval_by_review] = true
            i += 1
            continue
        elseif startswith(a, "--approval-by-review=")
            throw(ArgumentError("--approval-by-review does not take a value (use --approval-by-review)"))
        elseif a == "--color"
            opts[:color] !== nothing && throw(ArgumentError("duplicate --color"))
            if i + 1 > length(rest) || startswith(rest[i + 1], "-")
                throw(ArgumentError("--color requires auto|always|never"))
            end
            opts[:color] = parse_cli_color(rest[i + 1])
            i += 2
            continue
        elseif startswith(a, "--color=")
            opts[:color] !== nothing && throw(ArgumentError("duplicate --color"))
            opts[:color] = parse_cli_color(a[(length("--color=") + 1):end])
        elseif a == "--list"
            opts[:list] && throw(ArgumentError("duplicate --list"))
            cmd == "explain" ||
                throw(ArgumentError("unknown option for $cmd: --list"))
            opts[:list] = true
            i += 1
            continue
        elseif a == "--write"
            cmd == "ratchet" || throw(
                ArgumentError("unknown option for $cmd: --write (use agentrulelint ratchet --write)"),
            )
            opts[:write_ratchet] = true
        elseif startswith(a, "-")
            throw(ArgumentError("unknown option: $a"))
        else
            push!(positional, a)
        end
        i += 1
    end
    return positional, opts
end

function _emit_fail_closed(err, io = stderr)
    if err isa InternalError
        println(io, "AgentRuleLint internal error: ", err.msg)
        if !isempty(err.bt)
            Base.show_backtrace(io, err.bt)
            println(io)
        end
        return 3
    elseif is_fail_closed(err)
        println(io, "AgentRuleLint fail-closed: ", format_error(err))
        return 2
    elseif err isa ArgumentError
        println(io, "AgentRuleLint: ", err.msg)
        return 2
    else
        println(io, "AgentRuleLint bug: ", format_error(err))
        return 3
    end
end

"""Exit code for a thrown error after CLI catch (`InternalError` → 3, fail-closed / `ArgumentError` → 2, else → 3)."""
function exit_code_for_error(err)
    return _emit_fail_closed(err, devnull)
end

function _resolve_emit_format(::CheckResult, opts)
    fmt = opts[:format]
    if fmt === nothing
        return OutputFormat.HUMAN
    end
    return fmt
end

function _emit_config_notice_stderr(result::CheckResult, fmt::OutputFormat.T)
    fmt === OutputFormat.JSON || return nothing
    isempty(result.config_notice) && return nothing
    println(stderr, result.config_notice)
    return nothing
end

function _cli_respects_no_color()
    return haskey(ENV, "NO_COLOR") && !isempty(get(ENV, "NO_COLOR", ""))
end

function _emit(result::CheckResult, fmt::OutputFormat.T, opts; root::AbstractString = pwd())
    _emit_config_notice_stderr(result, fmt)
    out_path = opts[:output]
    if out_path === nothing
        io = resolve_cli_color(
            stdout,
            something(opts[:color], :auto);
            respect_no_color = _cli_respects_no_color(),
        )
        dw = opts[:diagnostic_width]
        text = if fmt === OutputFormat.JSON
            format_json(result)
        elseif dw === nothing
            format_human(result; root = root, io = io)
        else
            format_human(result; root = root, io = io, output_width = dw)
        end
        return print(text)
    end
    plain_io = IOContext(IOBuffer(), :color => false)
    dw = opts[:diagnostic_width]
    text = if fmt === OutputFormat.JSON
        format_json(result)
    elseif dw === nothing
        format_human(result; root = root, io = plain_io)
    else
        format_human(result; root = root, io = plain_io, output_width = dw)
    end
    return write(out_path, text)
end

function _resolve_diff_kw(opts)
    if opts[:diff_base] !== nothing
        return resolve_diff_base_arg(opts[:diff_base])
    elseif opts[:diff_mode]
        return DEFAULT_DIFF_BASE
    end
    return nothing
end

function _cli_check(positional::Vector{String}, opts, full_argv::Vector{String})
    root = pwd()
    paths = isempty(positional) ? String[] : positional
    started_at = run_log_now_utc()
    diff_base = _resolve_diff_kw(opts)
    run_log_policy, _ = resolve_check_policy(
        root;
        config_path = opts[:config_path],
        config_from = opts[:config_from],
        diff_base = diff_base,
        worktree_config = opts[:worktree_config],
    )
    try
        opts[:exit_severity] !== nothing && _parse_exit_severity_cli(opts[:exit_severity])
        validate_policy_source_kwargs(;
            config_path = opts[:config_path],
            config_from = opts[:config_from],
            worktree_config = opts[:worktree_config],
        )
        syntax_cli = opts[:syntax_version]
        syntax_cli !== nothing && parse_syntax_version_cli(syntax_cli)
        result = check(
            root;
            paths = paths,
            config_path = opts[:config_path],
            config_from = opts[:config_from],
            worktree_config = opts[:worktree_config],
            diff_base = diff_base,
            allow_paths = opts[:allow_paths],
            exit_severity = opts[:exit_severity],
            syntax_version_cli = syntax_cli,
            approval_by_review = opts[:approval_by_review],
        )
        fmt = _resolve_emit_format(result, opts)
        _emit(result, fmt, opts; root = root)
        exit_code = result.exit_code
        if run_log_enabled(run_log_policy)
            write_run_log_for_check_result!(
                root,
                run_log_policy,
                result,
                full_argv,
                started_at;
                diff_base = diff_base,
            )
        end
        return exit_code
    catch err
        if run_log_enabled(run_log_policy)
            ec = exit_code_for_error(err)
            try
                write_run_log_for_early_exit!(
                    root,
                    run_log_policy,
                    ec,
                    err;
                    argv = full_argv,
                    started_at = started_at,
                    diff_base = diff_base,
                    config_source = run_log_policy.config_source,
                )
            catch log_err
                log_err isa InterruptException && rethrow()
                suffix = "run log write failed: $(format_error(log_err))"
                if err isa ConfigError
                    throw(ConfigError(err.msg * "; " * suffix))
                elseif err isa GitError
                    throw(GitError(err.msg * "; " * suffix))
                elseif err isa SourceError
                    throw(SourceError(err.msg * "; " * suffix))
                elseif err isa ArgumentError
                    throw(ArgumentError(err.msg * "; " * suffix))
                elseif err isa InternalError
                    throw(InternalError(err.msg * "; " * suffix, err.bt))
                else
                    rethrow(err)
                end
            end
        end
        rethrow(err)
    end
end

function _cli_init(::Vector{String}, ::Dict)
    require_supported_platform!()
    root = pwd()
    reject_legacy_config_file!(root)
    path = joinpath(root, CONFIG_FILENAME)
    reject_worktree_symlink_policy_file!(root, CONFIG_FILENAME)
    isfile(path) &&
        throw(ConfigError("config already exists: $CONFIG_FILENAME"))
    write(path, render_init_config())
    println("Wrote $(abspath(path))")
    return 0
end

function _emit_explain_text(text::AbstractString, opts)
    out = opts[:output]
    if out !== nothing
        write(out, text)
    else
        print(text)
    end
    return nothing
end

function _cli_explain(positional::Vector{String}, opts)
    if opts[:list]
        !isempty(positional) &&
            throw(ArgumentError("explain --list does not take a rule id"))
        fmt = opts[:format] === nothing ? OutputFormat.HUMAN : opts[:format]
        text =
            fmt == OutputFormat.JSON ? format_explain_list_json() : format_explain_list_human()
        _emit_explain_text(text, opts)
        return 0
    end
    isempty(positional) &&
        throw(ArgumentError("explain requires <rule-id> (or agentrulelint explain --list)"))
    println(explain_rule(positional[1]; root = pwd()))
    return 0
end

function _cli_report(positional::Vector{String}, ::Dict)
    isempty(positional) && throw(ArgumentError("report requires <fingerprint>"))
    fp = positional[1]
    root = pwd()
    result = check(root)
    matches = filter(d -> d.fingerprint == fp, result.violations)
    if isempty(matches)
        result = check(root; apply_files_exclude = false)
        matches = filter(d -> d.fingerprint == fp, result.violations)
    end
    isempty(matches) && throw(ArgumentError("fingerprint not found: $fp"))
    d = first(matches)
    ap = joinpath(root, d.path)
    src = isfile(ap) ? normalize_source(read(ap, String)) : ""
    print(format_report(fp, d, src, result))
    return 0
end

function _ratchet_scope_paths(root::AbstractString, diff_base, paths::Vector{String}, policy::PolicyBundle)
    if diff_base !== nothing
        project_regexes = project_rule_path_regexes(policy)
        return Set(
            discover_files(root; paths = String[], diff_base = diff_base, project_regexes = project_regexes),
        )
    elseif !isempty(paths)
        project_regexes = project_rule_path_regexes(policy)
        return Set(discover_files(root; paths = paths, diff_base = nothing, project_regexes = project_regexes))
    end
    return Set{String}()
end

function _cli_ratchet(positional::Vector{String}, opts)
    root = pwd()
    paths = positional
    diff_base = _resolve_diff_kw(opts)
    validate_policy_source_kwargs(;
        config_path = opts[:config_path],
        config_from = opts[:config_from],
        worktree_config = opts[:worktree_config],
    )
    result, contexts = run_check_pipeline(
        root;
        paths = paths,
        config_path = opts[:config_path],
        config_from = opts[:config_from],
        worktree_config = opts[:worktree_config],
        diff_base = diff_base,
    )
    return git_run_scope() do
        policy, _ = resolve_check_policy(
            root;
            config_path = opts[:config_path],
            config_from = opts[:config_from],
            diff_base = diff_base,
            worktree_config = opts[:worktree_config],
        )
        scope_paths = _ratchet_scope_paths(root, diff_base, paths, policy)
        merge_scope = diff_base !== nothing || !isempty(paths)
        ratchet_write!(
            root,
            result,
            contexts;
            merge_scope = merge_scope,
            scope_paths = scope_paths,
            policy = policy,
        )
        println("Wrote $(abspath(joinpath(root, ".agentrulelint/ceilings.toml")))")
        return 0
    end
end

function _print_cli_help(cmd::String)
    if cmd == "check" || cmd == "help" || cmd == "-h" || cmd == "--help" || cmd == ""
        println(
            """
            Usage: agentrulelint check [paths...] [options]
                   agentrulelint init
                   agentrulelint explain <rule-id>|--list
                   agentrulelint ratchet --write [paths...] [options]
                   agentrulelint report <fingerprint>

            Commands:
              check    Lint Julia sources (default). Reads ceilings; does not write them.
              init     Write a starter $CONFIG_FILENAME in the current directory.
              explain  Print rule intent for <rule-id>, or list built-in rules with --list.
              ratchet  Update .agentrulelint/ceilings.toml from current violation counts (--write required).
              report   Emit anonymized JSON for a diagnostic fingerprint.

            Options (check and ratchet --write):
              --format human|json         Output format (default: human; invalid values exit 2)
              --config <path>             Alternate config file path
              --config-from <git-ref>     Load $(CONFIG_FILENAME) from a git ref
              --worktree-config           Under --diff, load $(CONFIG_FILENAME) from the working tree
              --diff [<base-ref>]         Limit to changed files/lines vs base (default: HEAD^1);
                                          policy loads from the same base unless overridden above
              --allow-paths GLOB,...      Trusted allowlist for scope-paths (requires --diff; not from config)
              --output <path>             Write formatted output to <path>
              --exit-severity forbid|deny|warn
                                          Fail at this level or above (default warn; CLI overrides config)
              --syntax-version MAJOR.MINOR  Julia syntax version for parsing (overrides target [compat] julia)
              --diagnostic-width N          Human output width (default 140 off TTY, else terminal width)
              --color auto|always|never     Human ANSI color (default auto; NO_COLOR disables)
              --approval-by-review          Defer protected-paths findings from exit (CLI only; see docs/levels-and-suppression.md)

            Config is fail-closed: unknown keys, rule levels, and preset names error.
            """,
        )
    elseif cmd == "explain"
        println(
            """
            Usage: agentrulelint explain <rule-id>
                   agentrulelint explain --list [options]

            Print rule intent and anchor semantics for <rule-id>, including built-in
            rules that are not enabled in the current config.

            --list                       List every built-in rule (RuleDef defaults only).
            --format human|json          Output format for --list (default: human)
            --output <path>              Write output to <path>
            """,
        )
    elseif cmd == "ratchet"
        println(
            """
            Usage: agentrulelint ratchet --write [paths...] [options]

            Writes .agentrulelint/ceilings.toml from current violation counts. --write is required.
            A plain check run never updates ceilings.
            Exit 0 when the file is written; 2 or 3 on failure (check findings do not change the exit code).

            Options: same as agentrulelint check (see agentrulelint --help).
            """,
        )
    else
        println("Run agentrulelint --help for usage.")
    end
    return nothing
end

function cli_main(args::AbstractVector{<:AbstractString})::Int
    argvec = String[string(a) for a in args]
    # agentrulelint-expect: silent-catch reason="CLI maps caught errors to fail-closed exit codes after Interrupt pass-through"
    try
        if length(argvec) >= 1 && argvec[1] in ("--version", "-V")
            println(string(AGENTRULELINT_VERSION))
            return 0
        end
        cmd = isempty(argvec) ? "check" : argvec[1]
        if cmd == "help" || cmd == "-h" || cmd == "--help"
            _print_cli_help("help")
            return 0
        end
        rest = length(argvec) > 1 ? argvec[2:end] : String[]
        known_cmds = ("check", "init", "explain", "ratchet", "report")
        cmd in known_cmds || throw(ArgumentError("unknown command: $cmd"))
        if "--help" in rest || "-h" in rest
            _print_cli_help(cmd)
            return 0
        end
        positional, opts = _parse_cli_args(cmd, rest)
        check_argv = if isempty(argvec)
            ["check"]
        else
            argvec
        end
        return if cmd == "check"
            _cli_check(positional, opts, check_argv)
        elseif cmd == "init"
            !isempty(positional) && throw(ArgumentError("init takes no arguments"))
            _cli_init(positional, opts)
        elseif cmd == "explain"
            _cli_explain(positional, opts)
        elseif cmd == "ratchet"
            opts[:write_ratchet] ||
                throw(ArgumentError("ratchet requires --write (updates .agentrulelint/ceilings.toml)"))
            _cli_ratchet(positional, opts)
        elseif cmd == "report"
            _cli_report(positional, opts)
        else
            throw(ArgumentError("unknown command: $cmd"))
        end
    catch err
        if err isa InterruptException
            rethrow()
        end
        return _emit_fail_closed(err)
    end
end

function (@main)(args::Vector{String})::Cint
    return Cint(cli_main(args))
end

function _setup_workload_parser_self_check()
    # agentrulelint-expect: silent-catch reason="precompile workload: parser self-check failures must not block package load"
    try
        _ = self_check_parser("1 + 1\n")
    catch err
        err isa InterruptException && rethrow()
    end
    return nothing
end

@setup_workload begin
    _setup_workload_parser_self_check()
end

end # module AgentRuleLint
