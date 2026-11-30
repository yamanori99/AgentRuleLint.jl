include("mutation_lib.jl")

const _MUTATION_NAME = "config rejects builtin rule intent/do_not override"

function _verify_builtin_doc_guard(root::AbstractString)
    script = joinpath("test", "mutation", "detectors", "config_reject_builtin_rule_doc_override.jl")
    cmd = _julia_project_cmd(root, script)
    return mutation_verify_detected(cmd; dir = root)
end

function _apply_doc_override_survival_patches!(root::AbstractString)
    cfg_path = joinpath(root, "src", "config.jl")
    cfg = read(cfg_path, String)
    cfg = replace(cfg, "_reject_builtin_rule_doc_override!(id, content)\n        " => ""; count = 1)
    cfg = replace(
        cfg,
        "rules[id] = fill_builtin_docs!(RuleSpec(id, origin, eff_level, \"\", \"\", \"\", extra))" =>
            "intent = _opt_string(content, \"intent\")\n        do_not = _opt_string(content, \"do_not\")\n        rules[id] = fill_builtin_docs!(RuleSpec(id, origin, eff_level, intent, do_not, \"\", extra))";
        count = 1,
    )
    write(cfg_path, cfg)

    keys_path = joinpath(root, "src", "config_keys.jl")
    keys = read(keys_path, String)
    keys = replace(
        keys,
        """const RULE_BUILTIN_CONFIG_TABLE = [ConfigKeyEntry("level", ConfigValueKind.LEVEL, false)]""" =>
            "const RULE_BUILTIN_CONFIG_TABLE = [\n    ConfigKeyEntry(\"level\", ConfigValueKind.LEVEL, false),\n    ConfigKeyEntry(\"intent\", ConfigValueKind.STRING, false),\n    ConfigKeyEntry(\"do_not\", ConfigValueKind.STRING, false),\n]";
        count = 1,
    )
    write(keys_path, keys)

    reg_path = joinpath(root, "src", "rules", "registry.jl")
    reg = read(reg_path, String)
    reg = replace(
        reg,
        "intent = def.intent" =>
            "intent = isempty(spec.intent) ? def.intent : spec.intent";
        count = 1,
    )
    reg = replace(
        reg,
        "do_not = def.do_not" => "do_not = isempty(spec.do_not) ? def.do_not : spec.do_not";
        count = 1,
    )
    write(reg_path, reg)
    return nothing
end

try
    real_status = read(`git -C $(MUTATION_ROOT) status --porcelain -- src`, String)
    isempty(strip(real_status)) ||
        error("$_MUTATION_NAME: real src/ dirty while mutating temp copy:\n$real_status")
    tmp = mktempdir()
    try
        cp(MUTATION_ROOT, tmp; force = true)
        _verify_builtin_doc_guard(tmp) &&
            error("$_MUTATION_NAME: verify is vacuous (reports mutation detected on unmutated copy)")
        println("  control: not detected")
        cp(MUTATION_ROOT, tmp; force = true)
        _apply_doc_override_survival_patches!(tmp)
        load_cmd = _julia_project_cmd(tmp, "-e", "using AgentRuleLint")
        load_proc = run(ignorestatus(setenv(load_cmd; dir = tmp)))
        _require_no_signal(load_proc, _MUTATION_NAME)
        load_proc.exitcode != 0 &&
            error("$_MUTATION_NAME: using AgentRuleLint failed after mutation")
        _verify_builtin_doc_guard(tmp) ||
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
