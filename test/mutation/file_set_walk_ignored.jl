include("mutation_lib.jl")

run_source_mutation(;
    name = "lint file set walks ignored paths",
    rel_path = "src/runner.jl",
    needle = "    return git_plain_lint_file_set(root, project_regexes)",
    replacement = raw"""    out = String[]
    for (dir, dirs, files) in walkdir(root)
        filter!(d -> d != ".git", dirs)
        for f in files
            rel = normalize_path(relpath(joinpath(dir, f), root))
            selected_for_lint(rel, project_regexes) || continue
            push!(out, rel)
        end
    end
    out = sort(unique(out))
    filter!(p -> !startswith(p, "test/fixtures/"), out)
    tracked_set = Set(git_tracked_files(root))
    _, n_tracked, n_untracked = _classify_lint_paths(root, out, tracked_set, project_regexes)
    return LintFileSet(out, n_tracked, n_untracked, 0)""",
    replace_count = 1,
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation_verify_file_set_ignored.jl")
        return mutation_verify_detected(cmd; dir = root)
    end,
)
