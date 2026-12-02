include("mutation_lib.jl")

const _MUTATION_NAME = "worktree policy files reject symlinks"

function _verify_symlink_guard(root::AbstractString)
    script = joinpath("test", "mutation", "detectors", "worktree_policy_symlink_guard.jl")
    cmd = _julia_project_cmd(root, script)
    return mutation_verify_detected(cmd; dir = root)
end

function _apply_symlink_guard_removal!(root::AbstractString)
    cfg_path = joinpath(root, "src", "config.jl")
    cfg = read(cfg_path, String)
    cfg = replace(
        cfg,
        """
            for part in parts
                cur = joinpath(cur, part)
                islink(cur) && throw(ConfigError("\$ap must be a regular file (symlinks are not allowed)"))
            end
        """ =>
            """
                islink(ap) && throw(ConfigError("\$ap must be a regular file (symlinks are not allowed)"))
            """;
        count = 1,
    )
    write(cfg_path, cfg)
    return nothing
end

try
    assert_real_src_clean()
    tmp = mktempdir()
    try
        cp(MUTATION_ROOT, tmp; force = true)
        _verify_symlink_guard(tmp) &&
            error("$_MUTATION_NAME: verify is vacuous (reports mutation detected on unmutated copy)")
        println("  control: not detected")
        cp(MUTATION_ROOT, tmp; force = true)
        _apply_symlink_guard_removal!(tmp)
        load_cmd = _julia_project_cmd(tmp, "-e", "using AgentRuleLint")
        load_proc = run(ignorestatus(setenv(load_cmd; dir = tmp)))
        _require_no_signal(load_proc, _MUTATION_NAME)
        load_proc.exitcode != 0 &&
            error("$_MUTATION_NAME: using AgentRuleLint failed after mutation")
        _verify_symlink_guard(tmp) ||
            throw(MutationSurvived("$_MUTATION_NAME: fail-closed check still passed after mutation"))
        println("  mutated: detected")
        println("PASS: ", _MUTATION_NAME)
    finally
        rm(tmp; recursive = true, force = true)
    end
    assert_real_src_clean()
catch err
    if err isa MutationSurvived
        println(stderr, err.msg)
        exit(1)
    elseif err isa MutationVerifyCrashed || err isa ErrorException
        showerror(stderr, err)
        println(stderr)
        exit(3)
    else
        rethrow(err)
    end
end
