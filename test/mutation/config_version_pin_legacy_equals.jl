include("mutation_lib.jl")
using AgentRuleLint

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "config version pin accepts =X.Y.Z again",
    rel_path = "src/config.jl",
    needle = "    if startswith(s, \"=\")\n        throw(\n            ConfigError(\n                \"agentrulelint_version \\\"=X.Y.Z\\\" is no longer accepted; write \\\"MAJOR.MINOR\\\" (for example \\\"0.1\\\")\",\n            ),\n        )\n    end",
    replacement = "    if startswith(s, \"=\")\n        return VersionNumber(s[2:end])\n    end",
    verify = root -> begin
        script = """
        using AgentRuleLint
        function _mutation_git_init!(dir)
            AgentRuleLint.run_git_cmd(dir, "init", "-q", "-b", "main"; cwd = dir)
            AgentRuleLint.run_git_cmd(dir, "config", "user.email", "mutation@test"; cwd = dir)
            AgentRuleLint.run_git_cmd(dir, "config", "user.name", "mutation"; cwd = dir)
            AgentRuleLint.run_git_cmd(dir, "add", "-A"; cwd = dir)
            AgentRuleLint.run_git_cmd(
                dir,
                "-c",
                "commit.gpgsign=false",
                "commit",
                "-q",
                "-m",
                "init",
                "--allow-empty";
                cwd = dir,
            )
            return nothing
        end
        tmp = mktempdir()
        try
            pkg = AgentRuleLint.AGENTRULELINT_VERSION
            pin = string("=", pkg.major, ".", pkg.minor, ".", pkg.patch)
            write(joinpath(tmp, ".AgentRuleLint.jl.toml"), "agentrulelint_version = \\\"\$(pin)\\\"\\n")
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
