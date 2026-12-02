# Regenerate test/goldens/output/* from live check output (same path as test_output_goldens.jl).
# Run: JULIA_LOAD_PATH="@:@stdlib" julia +1.13 --startup-file=no --project=. test/regenerate_output_goldens.jl

using AgentRuleLint

const TEST_DIR = @__DIR__
const ROOT = dirname(TEST_DIR)
include(joinpath(TEST_DIR, "golden_test_helpers.jl"))
include(joinpath(TEST_DIR, "git_test_helpers.jl"))

const OUTPUT_GOLDEN_DIR = joinpath(ROOT, "test", "goldens", "output")
const OUTPUT_GOLDEN_CORPUS_CONFIG = joinpath(ROOT, "test", ".AgentRuleLint.corpus.toml")
const OUTPUT_GOLDEN_WIDTH = 80
const OUTPUT_GOLDEN_EXPLAIN_IDS = (
    "analysis-incomplete",
    "expect-audit",
    "ceiling-ratchet",
    "manifest-sync",
    "protected-paths",
    "scope-paths",
    "shell-safety/process-pattern",
    "silent-catch",
    "test-integrity",
    "unsafe-boundary",
)
const OUTPUT_GOLDEN_NO_CONFIG_EXPLAIN_IDS = OUTPUT_GOLDEN_EXPLAIN_IDS

function _explain_golden_filename(id::AbstractString)
    return replace(id, "/" => "__") * ".txt"
end

function _temp_corpus_root(; config_text::Union{Nothing, AbstractString} = nothing)
    tmp = mktempdir()
    mkpath(joinpath(tmp, "test"))
    cp(joinpath(ROOT, "test", "corpus"), joinpath(tmp, "test", "corpus"); force = true)
    if config_text !== nothing
        write(joinpath(tmp, ".AgentRuleLint.jl.toml"), config_text)
    end
    AgentRuleLint.git_run_scope() do
        init_git_repo!(tmp)
        git_commit_all!(tmp, "golden")
    end
    return tmp
end

function _write_check_goldens(golden_dir::AbstractString, root::AbstractString; config_path = nothing)
    kwargs = Dict{Symbol, Any}(:paths => [joinpath("test", "corpus")])
    config_path !== nothing && (kwargs[:config_path] = config_path)
    res = AgentRuleLint.check(root; kwargs...)
    plain_io = IOContext(IOBuffer(), :color => false)
    git_kw = (; git_executable = res.git_executable, git_version = res.git_version)
    human = _golden_normalize_text(
        AgentRuleLint.format_human(
            res;
            root = root,
            io = plain_io,
            output_width = OUTPUT_GOLDEN_WIDTH,
        );
        git_kw...,
    )
    json = _golden_normalize_text(AgentRuleLint.format_json(res); git_kw...)
    write(joinpath(golden_dir, "check_human.txt"), human)
    write(joinpath(golden_dir, "check_json.txt"), json)
    return nothing
end

function _write_explain_goldens(golden_dir::AbstractString, ids; root::AbstractString)
    expl_dir = joinpath(golden_dir, "explain")
    mkpath(expl_dir)
    for id in ids
        got = AgentRuleLint.explain_rule(id; root = root)
        write(joinpath(expl_dir, _explain_golden_filename(id)), got * "\n")
    end
    return nothing
end

function main()
    _write_check_goldens(OUTPUT_GOLDEN_DIR, ROOT; config_path = OUTPUT_GOLDEN_CORPUS_CONFIG)
    _write_explain_goldens(OUTPUT_GOLDEN_DIR, OUTPUT_GOLDEN_EXPLAIN_IDS; root = ROOT)

    tmp = _temp_corpus_root()
    try
        gdir = joinpath(OUTPUT_GOLDEN_DIR, "no_config")
        _write_check_goldens(gdir, tmp)
        _write_explain_goldens(gdir, OUTPUT_GOLDEN_NO_CONFIG_EXPLAIN_IDS; root = tmp)
    finally
        rm(tmp; recursive = true, force = true)
    end

    fixture = read(
        joinpath(OUTPUT_GOLDEN_DIR, "minimal_config", ".AgentRuleLint.jl.toml"),
        String,
    )
    tmp2 = _temp_corpus_root(; config_text = fixture)
    try
        gdir = joinpath(OUTPUT_GOLDEN_DIR, "minimal_config")
        cfg = joinpath(tmp2, ".AgentRuleLint.jl.toml")
        _write_check_goldens(gdir, tmp2; config_path = cfg)
        _write_explain_goldens(gdir, OUTPUT_GOLDEN_EXPLAIN_IDS; root = tmp2)
    finally
        rm(tmp2; recursive = true, force = true)
    end
    println("regenerated output goldens under ", OUTPUT_GOLDEN_DIR)
    return nothing
end

main()
