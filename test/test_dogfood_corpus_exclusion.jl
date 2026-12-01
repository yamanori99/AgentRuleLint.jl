const _REPO_CFG = joinpath(ROOT, ".AgentRuleLint.jl.toml")
const _DOGFOOD_EXCLUDE_PIN = ["test/corpus/**"]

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

@testset "dogfood corpus exclusion" begin
    @testset "repo config dogfood.exclude_globs pinned" begin
        raw = AgentRuleLint.load_toml_file(_REPO_CFG)
        box = get(raw, "dogfood", nothing)
        @test box isa Dict
        globs = get(box, "exclude_globs", nothing)
        @test globs == _DOGFOOD_EXCLUDE_PIN
    end

    @testset "dogfood.sh passes --dogfood-excludes on every check" begin
        script = read(joinpath(ROOT, "scripts", "dogfood.sh"), String)
        check_calls = [m.match for m in eachmatch(r"-m AgentRuleLint check \\\n?", script)]
        @test !isempty(check_calls)
        n_flag = count("--dogfood-excludes", script)
        @test n_flag >= 3
        for block in eachmatch(
                r"-m AgentRuleLint check[\s\S]*?(?:\n\s+--format|\n\s+\$\{CHECK_APPROVAL)",
                script,
            )
            @test occursin("--dogfood-excludes", block.match)
        end
    end

    @testset "--dogfood-excludes without config globs is ConfigError" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                """
                agentrulelint_version = "0.1"

                [rules.test-integrity]
                level = "deny"
                """,
            )
            git_commit_all!(dir, "base")
            @test_throws AgentRuleLint.ConfigError AgentRuleLint.check(
                dir;
                dogfood_excludes = true,
            )
        finally
            rm(dir; recursive = true, force = true)
        end
    end

    @testset "--dogfood-excludes drops corpus; plain check keeps corpus" begin
        with_excludes = AgentRuleLint.check(ROOT; dogfood_excludes = true)
        plain = AgentRuleLint.check(ROOT)
        corpus_plain =
            count(v -> startswith(AgentRuleLint.normalize_path(v.path), "test/corpus/"), plain.violations)
        corpus_ex =
            count(v -> startswith(AgentRuleLint.normalize_path(v.path), "test/corpus/"), with_excludes.violations)
        @test corpus_plain > 0
        @test corpus_ex == 0
        non_corpus_plain = [
            v for v in plain.violations if !startswith(AgentRuleLint.normalize_path(v.path), "test/corpus/")
        ]
        non_corpus_ex = [
            v for v in with_excludes.violations if
                !startswith(AgentRuleLint.normalize_path(v.path), "test/corpus/")
        ]
        @test sort([(v.rule_id, v.path, v.message) for v in non_corpus_plain]) ==
            sort([(v.rule_id, v.path, v.message) for v in non_corpus_ex])
    end

    @testset "output goldens still scan test/corpus with explicit paths" begin
        res = AgentRuleLint.check(ROOT; paths = [joinpath("test", "corpus")])
        @test !isempty(res.violations)
        corpus_hits = count(
            v -> startswith(AgentRuleLint.normalize_path(v.path), "test/corpus/"),
            res.violations,
        )
        @test corpus_hits > 0
    end

    @testset "src and test drivers do not load corpus (static scan)" begin
        viol = _static_corpus_inclusion_scan(ROOT)
        # Limits: text/regex only; dynamic path construction and include outside src/test_*.jl are not scanned.
        isempty(viol) || error("corpus inclusion scan violations:\n" * join(viol, "\n"))
        @test true
    end
end
