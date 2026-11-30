include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT
const _RENAME_LINE2_EXPECT = "Set([2])"

run_source_mutation(;
    name = "diff unified drop rename path pair",
    rel_path = "src/diff.jl",
    needle = "append!(args, _git_diff_path_args(path_status, path, old_path))",
    replacement = "push!(args, normalize_path(path))",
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
            write(joinpath(dir, "src.jl"), "a = 1\\nb = 1\\nc = 1\\n")
            commit!("base")
            AgentRuleLint.run_git_cmd(dir, "mv", "src.jl", "dst.jl"; cwd = dir)
            write(joinpath(dir, "dst.jl"), "a = 1\\nb = 2\\nc = 1\\n")
            commit!("head")
            lines = AgentRuleLint.git_diff_changed_lines(
                dir,
                "HEAD^",
                "dst.jl";
                path_status = 'R',
                old_path = "src.jl",
            )
            lines == $_RENAME_LINE2_EXPECT ? exit(0) : exit($_DETECT)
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
