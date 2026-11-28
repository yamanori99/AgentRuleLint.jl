# Verify exit contract for manifest-sync source mutations:
# 0 = named testset still passes (mutation not detected)
# 42 = named testset failed (mutation detected)
# any other code = crash (load/syntax/unexpected)

const _DETECT = 42

_strip_ansi(s::AbstractString) = replace(s, r"\e\[[0-9;]*m" => "")

function _log_has_load_or_syntax_error(log::AbstractString)
    occursin("ParseError during", log) && return true
    occursin("syntax: error", log) && return true
    if occursin("ERROR: LoadError", log) && !occursin("Some tests did not pass", log)
        return true
    end
    return false
end

function _testset_failed_in_log(log::AbstractString, testset::AbstractString)
    for line in split(log, '\n')
        line = _strip_ansi(line)
        occursin(testset, line) || continue
        occursin("Test Failed at", line) && continue
        m = match(r"\|\s*([0-9]+)\s+([1-9][0-9]*)", line)
        m !== nothing && return true
    end
    return false
end

function _julia_project_cmd(project::AbstractString, args::AbstractString...)
    return Cmd(
        [
            Base.julia_cmd().exec...,
            "--compiled-modules=no",
            "--startup-file=no",
            "--project=$(project)",
            args...,
        ],
    )
end

function _run_manifest_sync_tests(root::AbstractString)
    test_dir = joinpath(root, "test")
    include_path = joinpath(test_dir, "test_manifest_sync.jl")
    helpers = joinpath(test_dir, "git_test_helpers.jl")
    script = """
    using Test, AgentRuleLint
    const ROOT = $(repr(root))
    include($(repr(helpers)))
    const run_git_cmd = AgentRuleLint.run_git_cmd
    const read_git_cmd = AgentRuleLint.read_git_cmd
    include($(repr(include_path)))
    """
    cmd = _julia_project_cmd(root, "-e", script)
    out_path = tempname()
    err_path = tempname()
    try
        run(pipeline(ignorestatus(cmd), stdout = out_path, stderr = err_path))
        out = isfile(out_path) ? read(out_path, String) : ""
        err = isfile(err_path) ? read(err_path, String) : ""
        return out * err
    finally
        rm(out_path, force = true)
        rm(err_path, force = true)
    end
end

function main()
    length(ARGS) >= 2 ||
        error("usage: manifest_sync_testset_verify.jl ROOT TESTSET_LABEL")
    root = abspath(ARGS[1])
    testset = ARGS[2]
    log = _run_manifest_sync_tests(root)
    _log_has_load_or_syntax_error(log) && exit(1)
    _testset_failed_in_log(log, testset) && exit(_DETECT)
    return exit(0)
end

if abspath(PROGRAM_FILE) == @__FILE__
    main()
end
