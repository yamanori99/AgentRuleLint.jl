include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "diff unified drop rename path pair",
    rel_path = "src/diff.jl",
    needle = "return [o, p]",
    replacement = "return [o]",
    verify = root -> begin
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
            write(joinpath(dir, "src.jl"), "x = 1\\n")
            commit!("base")
            AgentRuleLint.run_git_cmd(dir, "mv", "src.jl", "dst.jl"; cwd = dir)
            write(joinpath(dir, "dst.jl"), "x = 2\\n")
            commit!("head")
            lines = AgentRuleLint.git_diff_changed_lines(
                dir,
                "HEAD^",
                "dst.jl";
                path_status = 'R',
                old_path = "src.jl",
            )
            isempty(lines) ? exit($_DETECT) : exit(0)
        catch err
            err isa AgentRuleLint.GitError || rethrow(err)
            exit($_DETECT)
        finally
            rm(dir, recursive = true, force = true)
        end
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
