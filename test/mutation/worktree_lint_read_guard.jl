include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "plain check reads through worktree symlinks again",
    rel_path = "src/diff.jl",
    needle = """    !worktree_abspath_safe_to_read(ap) &&
        throw(SourceError(\"refusing to read through symlink: \$link_path\"))""",
    replacement = "    # symlink read guard removed",
    verify = root -> begin
        script = """
        using AgentRuleLint
        tmp = mktempdir()
        outside = mktempdir()
        try
            ver = string(AgentRuleLint.AGENTRULELINT_VERSION.major, ".", AgentRuleLint.AGENTRULELINT_VERSION.minor)
            run_git_cmd = AgentRuleLint.run_git_cmd
            run_git_cmd(tmp, "init", "-q", "-b", "main"; cwd = tmp)
            run_git_cmd(tmp, "config", "user.email", "mut@test"; cwd = tmp)
            run_git_cmd(tmp, "config", "user.name", "mut"; cwd = tmp)
            write(joinpath(tmp, ".AgentRuleLint.jl.toml"), \"\"\"
            agentrulelint_version = \\\"\$(ver)\\\"

            [[project_rules]]
            id = \\\"mut-lit\\\"
            level = \\\"deny\\\"
            paths = [\\\"**\\\"]
            forbid_literals = [\\\"MUT_PLAIN_SYMLINK_LIT\\\"]
            intent = \\\"\\\"
            do_not = \\\"\\\"
            \"\"\")
            write(joinpath(outside, "out.jl"), "x = \\\"MUT_PLAIN_SYMLINK_LIT\\\"\\n")
            symlink(joinpath(outside, "out.jl"), joinpath(tmp, "linked.jl"))
            run_git_cmd(tmp, "add", ".AgentRuleLint.jl.toml", "linked.jl"; cwd = tmp)
            run_git_cmd(tmp, "-c", "commit.gpgsign=false", "commit", "-q", "-m", "base"; cwd = tmp)
            res = AgentRuleLint.check(tmp)
            n = count(
                d -> d.rule_id == "project/mut-lit" && d.path == "linked.jl" && !d.suppressed,
                res.violations,
            )
            n > 0 ? exit($_DETECT) : exit(0)
        finally
            rm(tmp, recursive = true, force = true)
            rm(outside, recursive = true, force = true)
        end
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
