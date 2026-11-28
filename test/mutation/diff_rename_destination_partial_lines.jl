include("mutation_lib.jl")
using AgentRuleLint

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "diff rename destination partial lines only",
    rel_path = "src/diff.jl",
    needle = """
                    old_path = old_path,
                )
                _whole_destination_changed_lines(root, path)
            else
                git_diff_changed_lines(
    """,
    replacement = """
                    old_path = old_path,
                )
            else
                git_diff_changed_lines(
    """,
    verify = root -> begin
        cfg_file = repr(AgentRuleLint.CONFIG_FILENAME)
        script = """
        using AgentRuleLint
        dir = mktempdir()
        try
            AgentRuleLint.run_git_cmd(dir, "init", "-q", "-b", "main"; cwd = dir)
            AgentRuleLint.run_git_cmd(dir, "config", "user.email", "t@t"; cwd = dir)
            AgentRuleLint.run_git_cmd(dir, "config", "user.name", "t"; cwd = dir)
            function commit!(m)
                AgentRuleLint.run_git_cmd(dir, "add", "-A"; cwd = dir)
                AgentRuleLint.run_git_cmd(dir, "-c", "commit.gpgsign=false", "commit", "-q", "-m", m; cwd = dir)
            end
            pkg = AgentRuleLint.AGENTRULELINT_VERSION
            ver = string(pkg.major, ".", pkg.minor)
            cfg =
                "agentrulelint_version = \\\"" * ver *
                "\\\"\\n[[project_rules]]\\nid = \\\"diff-literal\\\"\\nlevel = \\\"deny\\\"\\npaths = [\\\"**\\\"]\\nforbid_literals = [\\\"FORBIDDEN_DIFF_TOKEN\\\"]\\nintent = \\\"\\\"\\ndo_not = \\\"\\\"\\n"
            write(joinpath(dir, $cfg_file), cfg)
            write(joinpath(dir,"old.jl"), "x = \\\"FORBIDDEN_DIFF_TOKEN\\\"\\n")
            commit!("base")
            AgentRuleLint.run_git_cmd(dir, "mv", "old.jl", "new.jl"; cwd = dir)
            commit!("rename")
            res = AgentRuleLint.check(dir; diff_base="HEAD^")
            res.exit_code == 1 || exit($_DETECT)
            any(d -> d.rule_id == "project/diff-literal" && d.path == "new.jl", res.violations) || exit($_DETECT)
            exit(0)
        finally
            rm(dir, recursive=true, force=true)
        end
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
