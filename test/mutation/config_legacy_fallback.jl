include("mutation_lib.jl")
using AgentRuleLint

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "config legacy filename fallback",
    rel_path = "src/config.jl",
    needle = join(
        ["    reject_legacy_config_file!(root)", "    given, cfg = resolve_user_config_path(root, config_path)"],
        '\n',
    ),
    replacement = """    cfg = something(config_path, begin
        p = joinpath(abspath(root), CONFIG_FILENAME)
        isfile(p) ? p : joinpath(abspath(root), LEGACY_CONFIG_FILENAME)
    end)
    given = config_path""",
    verify = root -> begin
        legacy = repr(AgentRuleLint.LEGACY_CONFIG_FILENAME)
        script = """
        using AgentRuleLint
        function _mutation_git_init!(dir)
            cd(dir) do
                run(`git init -q -b main`)
                run(`git config user.email mutation@test`)
                run(`git config user.name mutation`)
                run(`git add -A`)
                run(`git -c commit.gpgsign=false commit -q -m init --allow-empty`)
            end
            return nothing
        end
        tmp = mktempdir()
        try
            write(joinpath(tmp, $legacy), "agentrulelint_version = \\\"0.1\\\"\\n")
            _mutation_git_init!(tmp)
            try
                AgentRuleLint.check(tmp)
                exit($_DETECT)
            catch err
                err isa AgentRuleLint.ConfigError || rethrow(err)
                exit(0)
            end
        finally
            rm(tmp, recursive=true, force=true)
        end
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
