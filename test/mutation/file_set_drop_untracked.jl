include("mutation_lib.jl")

run_source_mutation(;
    name = "lint file set drops untracked paths",
    rel_path = "src/file_set.jl",
    needle = raw"""function git_untracked_not_ignored_files(root::AbstractString)
        root = _git_root(root)
        prefix = "$CHECK_FILE_SET_FEATURE requires git: git ls-files failed for $(root)"
        bytes = try
            _git_ls_files_z(root, "--others", "--exclude-standard"; error_prefix = prefix)
        catch err
            err isa InterruptException && rethrow()
            err isa GitError && rethrow()
            throw(GitError("$prefix: $(format_error(err))"))
        end
        return _parse_git_ls_files_z(bytes)
    end""",
    replacement = raw"""function git_untracked_not_ignored_files(root::AbstractString)
        return String[]
    end""",
    replace_count = 1,
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation_verify_file_set_untracked.jl")
        return mutation_verify_detected(cmd; dir = root)
    end,
)
