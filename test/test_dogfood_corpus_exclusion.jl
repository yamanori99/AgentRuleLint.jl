const _REPO_CFG = joinpath(ROOT, ".AgentRuleLint.jl.toml")
const _CORPUS_CFG = joinpath(ROOT, "test", ".AgentRuleLint.corpus.toml")
const _FILES_EXCLUDE_PIN = ["test/corpus/**"]

const _CORPUS_LOAD_PATTERNS = (
    r"\binclude\s*\(\s*[^)]*test/corpus" => "include(...test/corpus...)",
    r"\binclude\s*\(\s*[^)]*test[\\/](?:\.\./)*corpus" => "include(...corpus...)",
    r"\brequire\s*\(\s*[^)]*test/corpus" => "require(...test/corpus...)",
    r"\bevalfile\s*\(\s*[^)]*test/corpus" => "evalfile(...test/corpus...)",
    r"\bread\s*\([^)]*test/corpus[^)]*\)[^;\n]*\beval\b" => "read(...test/corpus...); eval",
)

function _static_corpus_inclusion_scan(root::AbstractString)
    targets = String[]
    for (dir, _, files) in walkdir(joinpath(root, "src"))
        for f in files
            endswith(f, ".jl") || continue
            push!(targets, joinpath(dir, f))
        end
    end
    push!(targets, joinpath(root, "test", "runtests.jl"))
    for f in readdir(joinpath(root, "test"))
        (startswith(f, "test_") && endswith(f, ".jl")) || continue
        push!(targets, joinpath(root, "test", f))
    end
    violations = String[]
    for path in targets
        rel = relpath(path, root)
        basename(path) == "test_dogfood_corpus_exclusion.jl" && continue
        body = read(path, String)
        for (lineno, line) in enumerate(split(body, '\n'; keepempty = true))
            for (rx, label) in _CORPUS_LOAD_PATTERNS
                m = match(rx, line)
                m === nothing && continue
                push!(violations, "$rel:$lineno ($label): $(strip(m.match))")
            end
        end
    end
    return violations
end

function _ver_cfg(body::AbstractString)
    return "agentrulelint_version = \"0.1\"\n" * body
end

function _config_without_files_exclude(raw::Dict)
    out = Dict(k => v for (k, v) in raw)
    delete!(out, "files")
    return out
end

@testset "dogfood corpus exclusion" begin
    @testset "repo config files.exclude pinned" begin
        raw = AgentRuleLint.load_toml_file(ROOT, _REPO_CFG)
        box = get(raw, "files", nothing)
        @test box isa Dict
        globs = get(box, "exclude", nothing)
        @test globs == _FILES_EXCLUDE_PIN
    end

    @testset "corpus golden config matches repo except files.exclude" begin
        repo_raw = AgentRuleLint.load_toml_file(ROOT, _REPO_CFG)
        corpus_raw = AgentRuleLint.load_toml_file(ROOT, _CORPUS_CFG)
        @test _config_without_files_exclude(repo_raw) == corpus_raw
        @test !haskey(corpus_raw, "files")
        policy = AgentRuleLint.resolve_policy(ROOT; config_path = _CORPUS_CFG)
        @test isempty(policy.files_exclude_regexes)
    end

    @testset "default scan excludes corpus via config; explicit paths keep corpus" begin
        default_scan = AgentRuleLint.check(ROOT)
        corpus_scan = AgentRuleLint.check(
            ROOT;
            paths = [joinpath("test", "corpus")],
            config_path = _CORPUS_CFG,
        )
        corpus_default = count(
            v -> startswith(AgentRuleLint.normalize_path(v.path), "test/corpus/"),
            default_scan.violations,
        )
        corpus_explicit = count(
            v -> startswith(AgentRuleLint.normalize_path(v.path), "test/corpus/"),
            corpus_scan.violations,
        )
        @test corpus_default == 0
        @test corpus_explicit > 0
        non_corpus = [
            v for v in default_scan.violations if
                !startswith(AgentRuleLint.normalize_path(v.path), "test/corpus/")
        ]
        @test !isempty(non_corpus)
    end

    @testset "CLI --config-from on diff ignores HEAD widened files.exclude" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            mkpath(joinpath(dir, "test", "corpus"))
            write(
                joinpath(dir, "test", "corpus", "x.jl"),
                "try\ncatch\nend\n# expect silent-catch silent catch\n",
            )
            write(
                joinpath(dir, "src.jl"),
                "x = 1\n",
            )
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                _ver_cfg(
                    """
                    [files]
                    exclude = ["test/corpus/**"]

                    [rules.silent-catch]
                    level = "deny"
                    """,
                ),
            )
            git_commit_all!(dir, "base")
            write(joinpath(dir, "src.jl"), "try\ncatch\nend\n# expect silent-catch silent catch\n")
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                _ver_cfg(
                    """
                    [files]
                    exclude = ["test/corpus/**", "src.jl"]

                    [rules.silent-catch]
                    level = "deny"
                    """,
                ),
            )
            git_commit_all!(dir, "head widen exclude")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1", config_from = "HEAD^1")
                src_hits = filter(
                    v -> AgentRuleLint.normalize_path(v.path) == "src.jl" &&
                        v.rule_id == "silent-catch" &&
                        !v.suppressed,
                    res.violations,
                )
                @test length(src_hits) == 1
                corpus_hits = count(
                    v -> startswith(AgentRuleLint.normalize_path(v.path), "test/corpus/"),
                    res.violations,
                )
                @test corpus_hits == 0
            end
        finally
            rm(dir; recursive = true, force = true)
        end
    end

    @testset "src and test drivers do not load corpus (static scan)" begin
        viol = _static_corpus_inclusion_scan(ROOT)
        # Limits: text/regex only; dynamic path construction and include outside src/test_*.jl are not scanned.
        @test viol == String[]
    end
end
