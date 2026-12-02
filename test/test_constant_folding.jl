@testset "constant folding" begin
    src = "s = \"a\" * \"b\"\n"
    tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)
    folds = AgentRuleLint.collect_folded_string_exprs(tree, src).folds
    vals = [f.value for f in folds]
    @test "ab" in vals
    full = only(filter(f -> f.value == "ab", folds))
    @test full.byte_start > 0
    @test full.byte_end >= full.byte_start

    @testset "char literal in concatenation" begin
        src = "x = \"MAR\" * 'K'\n"
        tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)
        vals = [f.value for f in AgentRuleLint.collect_folded_string_exprs(tree, src).folds]
        @test "MARK" in vals
    end

    @testset "char and string escapes decode via JuliaSyntax.parse_julia_literal" begin
        cases = [
            ("x = \"MAR\" * '\\x4b'\n", "MARK"),
            ("x = \"MA\" * '\\x52'\n", "MAR"),
            ("x = \"MAR\" * '\\u004b'\n", "MARK"),
            ("x = 'K' * \"AR\"\n", "KAR"),
            ("x = '\\113' * \"AR\"\n", "KAR"),
            ("x = '\\n'\n", "\n"),
            ("x = \"MAR\" * '\\''\n", "MAR'"),
            ("x = \"MAR\" * '\\\\'\n", "MAR\\"),
            ("x = \"MA\\x52\"\n", "MAR"),
            ("x = string(\"MAR\", '\\x4b')\n", "MARK"),
        ]
        for (src, want) in cases
            tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)
            vals = [f.value for f in AgentRuleLint.collect_folded_string_exprs(tree, src).folds]
            @test want in vals
        end
        tree = AgentRuleLint.parse_source("x = '\\U0000004b'\n"; syntax_version = VERSION)
        vals = [f.value for f in AgentRuleLint.collect_folded_string_exprs(tree, "x = '\\U0000004b'\n").folds]
        @test "K" in vals
    end

    @testset "literal decode ErrorVal is fail-closed (analysis-incomplete for forbid_literals)" begin
        src = "x = \"MAR\" * 'K'\n"
        tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)
        res = AgentRuleLint.with_fold_literal_decode_force_error() do
            AgentRuleLint.collect_folded_string_exprs(tree, src)
        end
        @test res.literal_decode_failed
        cfg = """
        agentrulelint_version = \"$(agentrulelint_version_pin())\"

        [[project_rules]]
        id = \"mark-fold\"
        level = \"deny\"
        paths = [\"**\"]
        forbid_literals = [\"MARK\"]
        intent = \"\"
        do_not = \"\"
        """
        root = abspath(mktempdir())
        try
            write(joinpath(root, ".AgentRuleLint.jl.toml"), cfg)
            write(joinpath(root, "bad.jl"), src)
            prepare_plain_check_root!(root)
            AgentRuleLint.with_fold_literal_decode_force_error() do
                lint = AgentRuleLint.check(root; paths = ["bad.jl"])
                incomplete = filter(AgentRuleLint.is_analysis_incomplete, lint.violations)
                @test length(incomplete) == 1
                @test occursin("literal could not be decoded", incomplete[1].message)
                @test occursin("(project/mark-fold)", incomplete[1].message)
                deny = filter(v -> v.rule_id == "project/mark-fold", lint.violations)
                @test isempty(deny)
            end
        finally
            rm(root, recursive = true, force = true)
        end
    end

    @testset "char literal in string()" begin
        src = "x = string(\"MAR\", 'K')\n"
        tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)
        vals = [f.value for f in AgentRuleLint.collect_folded_string_exprs(tree, src).folds]
        @test "MARK" in vals
    end

    @testset "String([...]) folds bytes" begin
        for (src, want) in (
                ("x = String([77, 65, 82, 75])\n", "MARK"),
                ("x = String([0x4d, 0x41, 0x52, 0x4b])\n", "MARK"),
                ("x = String([101, 118])\n", "ev"),
            )
            tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)
            vals = [f.value for f in AgentRuleLint.collect_folded_string_exprs(tree, src).folds]
            @test want in vals
        end
    end

    @testset "parens wrapper folds" begin
        src = "x = (\"MA\" * 'R') * 'K'\n"
        tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)
        vals = [f.value for f in AgentRuleLint.collect_folded_string_exprs(tree, src).folds]
        @test "MARK" in vals
    end

    @testset "String([...]) parenthesized byte" begin
        src = "x = String([0x4d, (0x41), 0x52, 0x4b])\n"
        tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)
        vals = [f.value for f in AgentRuleLint.collect_folded_string_exprs(tree, src).folds]
        @test "MARK" in vals
    end

    @testset "String byte edge cases (fail closed)" begin
        @testset "hex underscore literal" begin
            src = "x = String([0x4_d])\n"
            tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)
            vals = [f.value for f in AgentRuleLint.collect_folded_string_exprs(tree, src).folds]
            @test "M" in vals
        end
        @testset "nested paren byte" begin
            src = "x = String([((0x41))])\n"
            tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)
            vals = [f.value for f in AgentRuleLint.collect_folded_string_exprs(tree, src).folds]
            @test "A" in vals
        end
        @testset "indexing ref does not fold" begin
            src = "x = String(buf[0x4d, :])\n"
            tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)
            vals = [f.value for f in AgentRuleLint.collect_folded_string_exprs(tree, src).folds]
            @test "M" ∉ vals
        end
        @testset "mixed vect with identifier does not fold" begin
            src = "x = String([0x4d, foo])\n"
            tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)
            vals = [f.value for f in AgentRuleLint.collect_folded_string_exprs(tree, src).folds]
            @test "M" ∉ vals
        end
        @testset "out-of-range byte does not fold or throw" begin
            for src in ("x = String([0x100])\n", "x = String([999])\n", "x = String([-1])\n")
                tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)
                res = AgentRuleLint.collect_folded_string_exprs(tree, src)
                @test isempty(res.folds)
                @test !res.budget_exceeded
            end
        end
    end

    @testset "corpus sources never throw from constant folder" begin
        corpus_dir = joinpath(@__DIR__, "corpus")
        for (root, _, files) in walkdir(corpus_dir)
            for f in files
                endswith(f, ".jl") || continue
                path = joinpath(root, f)
                src = read(path, String)
                tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)
                res = AgentRuleLint.collect_folded_string_exprs(tree, src)
                @test res isa AgentRuleLint.FoldCollectResult
            end
        end
    end

    @testset "forbid_literals MARK (folded corpus)" begin
        mark_corpus = (
            "fold_char_star_mark.jl",
            "fold_string_char_mark.jl",
            "fold_string_esc_mark.jl",
            "fold_string_hex_mark.jl",
            "fold_string_int_mark.jl",
        )
        cfg = """
        agentrulelint_version = \"$(agentrulelint_version_pin())\"

        [[project_rules]]
        id = \"mark-fold\"
        level = \"deny\"
        paths = [\"**\"]
        forbid_literals = [\"MARK\"]
        intent = \"\"
        do_not = \"\"
        """
        for file in mark_corpus
            root = abspath(mktempdir())
            try
                write(joinpath(root, ".AgentRuleLint.jl.toml"), cfg)
                cp(joinpath(@__DIR__, "corpus", file), joinpath(root, file))
                prepare_plain_check_root!(root)
                res = AgentRuleLint.check(root; paths = [file])
                hits = filter(
                    d -> d.rule_id == "project/mark-fold" && d.message == "forbidden literal matched (folded)",
                    res.violations,
                )
                @test length(hits) == 1
            finally
                rm(root, recursive = true, force = true)
            end
        end
    end
end
