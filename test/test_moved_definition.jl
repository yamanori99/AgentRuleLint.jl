@testset "moved-definition" begin
    ver = agentrulelint_version_pin()
    root = abspath(joinpath(@__DIR__, ".."))

    function moved_def_cfg(level::String = "deny"; preset_only::Bool = false)
        base = """
        agentrulelint_version = \"$(ver)\"
        presets = [\"moved-definition\"]
        """
        preset_only && return base
        return base * """

            [rules.moved-definition]
            level = \"$level\"
            """
    end

    _HELPER_BODY = """
    function _json_str(x)
        return JSON.json(x)
    end
    """

    function _fingerprint_pair(src_a::String, src_b::String)
        tree_a = AgentRuleLint.parse_source(src_a)
        tree_b = AgentRuleLint.parse_source(src_b)
        da = AgentRuleLint.collect_toplevel_definitions(tree_a, AgentRuleLint.normalize_source(src_a))
        db = AgentRuleLint.collect_toplevel_definitions(tree_b, AgentRuleLint.normalize_source(src_b))
        @test length(da) == 1
        @test length(db) == 1
        return AgentRuleLint.definition_fingerprint(da[1]), AgentRuleLint.definition_fingerprint(db[1])
    end

    @testset "alpha fingerprint: rename-only functions match" begin
        fp_a, fp_b = _fingerprint_pair(
            "function foo(a)\n    return a + 1\nend",
            "function bar(b)\n    return b + 1\nend",
        )
        @test fp_a == fp_b
        fp_c = _fingerprint_pair(
            "function baz(c)\n    return c + 2\nend",
            "function baz(c)\n    return c + 2\nend",
        )[1]
        @test fp_c != fp_a
    end

    @testset "alpha fingerprint false positives: free names and const names differ" begin
        fp_sin, fp_cos = _fingerprint_pair(
            "function f(x)\n    return sin(x)\nend",
            "function f(x)\n    return cos(x)\nend",
        )
        @test fp_sin != fp_cos

        fp_f, fp_g = _fingerprint_pair(
            "function f(x, y)\n    return x\nend",
            "function g(x, y)\n    return y\nend",
        )
        @test fp_f != fp_g

        fp_i, fp_s = _fingerprint_pair(
            "function f(x::Int)\n    return x\nend",
            "function f(x::String)\n    return x\nend",
        )
        @test fp_i != fp_s

        fp_foo, fp_bar = _fingerprint_pair("const FOO = 1", "const BAR = 1")
        @test fp_foo != fp_bar
    end

    @testset "method overloads stay distinct" begin
        src = """
        function duo(x)
            return x
        end
        function duo(y::Int)
            return y
        end
        """
        tree = AgentRuleLint.parse_source(src)
        defs = AgentRuleLint.collect_toplevel_definitions(tree, AgentRuleLint.normalize_source(src))
        @test length(defs) == 2
        @test defs[1].name == "duo" && defs[2].name == "duo"
        @test AgentRuleLint.definition_fingerprint(defs[1]) != AgentRuleLint.definition_fingerprint(defs[2])
    end

    @testset "corpus fixtures are exercised" begin
        observed = read(joinpath(root, "test/corpus/moved_definition_observed_json_helper.jl"), String)
        similar = read(joinpath(root, "test/corpus/moved_definition_similar_body.jl"), String)
        fp_obs, fp_alt = _fingerprint_pair(
            observed,
            """
            function _report_json_str(x)
                return JSON.json(x)
            end
            """,
        )
        @test fp_obs == fp_alt
        fp_sim = _fingerprint_pair(similar, similar)[1]
        @test fp_sim != fp_obs
    end

    @testset "module and testset definitions are collected" begin
        mod_src = """
        module M
        function wrapped(x)
            return x
        end
        end
        """
        mod_defs = AgentRuleLint.collect_toplevel_definitions(
            AgentRuleLint.parse_source(mod_src),
            AgentRuleLint.normalize_source(mod_src),
        )
        @test length(mod_defs) == 1
        @test mod_defs[1].name == "wrapped"

        ts_src = """
        @testset "box" begin
            function in_ts(x)
                return x
            end
        end
        """
        ts_defs = AgentRuleLint.collect_toplevel_definitions(
            AgentRuleLint.parse_source(ts_src),
            AgentRuleLint.normalize_source(ts_src),
        )
        @test length(ts_defs) == 1
        @test ts_defs[1].name == "in_ts"
    end

    @testset "config without preset is fail-closed" begin
        dir = mktempdir()
        try
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                """
                agentrulelint_version = \"$(ver)\"

                [rules.moved-definition]
                level = \"deny\"
                """,
            )
            @test_throws AgentRuleLint.ConfigError AgentRuleLint.load_policy(dir)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "preset only enables rule at default warn level" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), moved_def_cfg(; preset_only = true))
            mkpath(joinpath(dir, "src"))
            write(joinpath(dir, "src", "json.jl"), _HELPER_BODY)
            mkpath(joinpath(dir, "src", "format"))
            write(joinpath(dir, "src", "format", "report.jl"), "# empty\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "src", "json.jl"), "# removed\n")
            write(
                joinpath(dir, "src", "format", "report.jl"),
                """
                function _report_json_str(x)
                    return JSON.json(x)
                end
                """,
            )
            git_commit_all!(dir, "move")
            res = cd(dir) do
                AgentRuleLint.check(dir; diff_base = "HEAD^1")
            end
            hits = filter(
                d -> d.rule_id == "moved-definition",
                AgentRuleLint.active_violations(res.violations),
            )
            @test length(hits) == 1
            @test hits[1].level == AgentRuleLint.Level.WARN
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "no diff mode reports nothing" begin
        dir = mktempdir()
        try
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), moved_def_cfg())
            mkpath(joinpath(dir, "src"))
            write(joinpath(dir, "src", "a.jl"), _HELPER_BODY)
            res = AgentRuleLint.check(dir)
            hits = filter(d -> d.rule_id == "moved-definition", res.violations)
            @test isempty(hits)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "observed: delete helper in src, re-add under new name in another file" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), moved_def_cfg())
            mkpath(joinpath(dir, "src"))
            write(joinpath(dir, "src", "json.jl"), _HELPER_BODY)
            mkpath(joinpath(dir, "src", "format"))
            write(joinpath(dir, "src", "format", "report.jl"), "# empty\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "src", "json.jl"), "# removed\n")
            write(
                joinpath(dir, "src", "format", "report.jl"),
                """
                function _report_json_str(x)
                    return JSON.json(x)
                end
                """,
            )
            git_commit_all!(dir, "move")
            res = cd(dir) do
                AgentRuleLint.check(dir; diff_base = "HEAD^1")
            end
            hits = filter(
                d -> d.rule_id == "moved-definition",
                AgentRuleLint.active_violations(res.violations),
            )
            @test length(hits) == 1
            @test hits[1].path == "src/format/report.jl"
            @test occursin("_json_str", hits[1].message)
            @test occursin("_report_json_str", hits[1].message)
            @test occursin("protected", hits[1].message) == false
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "observed: protected-path deletion reappears unprotected" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            cfg = moved_def_cfg()
            cfg *= """

            [rules.protected-paths]
            level = \"forbid\"
            paths = [
              { glob = \"guard/**\", reason = \"test guard.\" },
            ]
            """
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "guard"))
            write(
                joinpath(dir, "guard", "old.jl"),
                """
                function guarded_helper(x)
                    return x
                end
                """,
            )
            mkpath(joinpath(dir, "src"))
            write(joinpath(dir, "src", "new.jl"), "1\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "guard", "old.jl"), "# gone\n")
            write(
                joinpath(dir, "src", "new.jl"),
                """
                function other_helper(y)
                    return y
                end
                """,
            )
            git_commit_all!(dir, "move")
            res = cd(dir) do
                AgentRuleLint.check(dir; diff_base = "HEAD^1")
            end
            hits = filter(
                d -> d.rule_id == "moved-definition",
                AgentRuleLint.active_violations(res.violations),
            )
            @test length(hits) == 1
            @test occursin("protected path", hits[1].message)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "same-file rename is reported" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), moved_def_cfg())
            mkpath(joinpath(dir, "src"))
            write(
                joinpath(dir, "src", "one.jl"),
                """
                function old_name(x)
                    return x
                end
                """,
            )
            git_commit_all!(dir, "base")
            write(
                joinpath(dir, "src", "one.jl"),
                """
                function new_name(x)
                    return x
                end
                """,
            )
            git_commit_all!(dir, "rename")
            res = cd(dir) do
                AgentRuleLint.check(dir; diff_base = "HEAD^1")
            end
            hits = filter(
                d -> d.rule_id == "moved-definition",
                AgentRuleLint.active_violations(res.violations),
            )
            @test length(hits) == 1
            @test occursin("same file, renamed", hits[1].message)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "editing one overload does not treat the other as moved" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), moved_def_cfg())
            mkpath(joinpath(dir, "src"))
            write(
                joinpath(dir, "src", "mix.jl"),
                """
                function pair(x)
                    return x
                end
                function pair(y::Int)
                    return y
                end
                """,
            )
            git_commit_all!(dir, "base")
            write(
                joinpath(dir, "src", "mix.jl"),
                """
                function pair(x)
                    return x
                end
                function pair(y::Int)
                    return y + 1
                end
                """,
            )
            git_commit_all!(dir, "tweak")
            res = cd(dir) do
                AgentRuleLint.check(dir; diff_base = "HEAD^1")
            end
            hits = filter(d -> d.rule_id == "moved-definition", res.violations)
            @test isempty(hits)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "false positive: similar but not identical body" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), moved_def_cfg())
            mkpath(joinpath(dir, "src"))
            write(
                joinpath(dir, "src", "a.jl"),
                """
                function helper(x)
                    return x + 1
                end
                """,
            )
            mkpath(joinpath(dir, "lib"))
            write(joinpath(dir, "lib", "b.jl"), "1\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "src", "a.jl"), "# removed\n")
            write(
                joinpath(dir, "lib", "b.jl"),
                """
                function helper2(y)
                    return y + 2
                end
                """,
            )
            git_commit_all!(dir, "diff")
            res = cd(dir) do
                AgentRuleLint.check(dir; diff_base = "HEAD^1")
            end
            hits = filter(d -> d.rule_id == "moved-definition", res.violations)
            @test isempty(hits)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    function _moved_diff_hits!(dir::String)
        res = cd(dir) do
            AgentRuleLint.check(dir; diff_base = "HEAD^1")
        end
        return filter(
            d -> d.rule_id == "moved-definition",
            AgentRuleLint.active_violations(res.violations),
        )
    end

    @testset "fingerprint: interface literals must not match" begin
        for (a, b) in (
                (
                    read(joinpath(root, "test/corpus/moved_definition_fp_field_access.jl"), String),
                    """
                    function b(p)
                        return cs.p
                    end
                    """,
                ),
                (
                    read(joinpath(root, "test/corpus/moved_definition_fp_call_kwarg.jl"), String),
                    """
                    function h(x)
                        return g(; p = 1)
                    end
                    """,
                ),
                (
                    read(joinpath(root, "test/corpus/moved_definition_fp_call_kwarg_comma.jl"), String),
                    """
                    function h(x)
                        return g(1, p = 1)
                    end
                    """,
                ),
                (
                    read(joinpath(root, "test/corpus/moved_definition_fp_comprehension_body.jl"), String),
                    """
                    function h()
                        return [G2 for i in a]
                    end
                    """,
                ),
                (
                    read(joinpath(root, "test/corpus/moved_definition_fp_tuple_rhs.jl"), String),
                    """
                    function h()
                        t = (H1, H2)
                        return t
                    end
                    """,
                ),
                (
                    read(joinpath(root, "test/corpus/moved_definition_fp_named_tuple.jl"), String),
                    """
                    function f()
                        return (p = 1,)
                    end
                    """,
                ),
                (
                    read(joinpath(root, "test/corpus/moved_definition_fp_qualified_callee.jl"), String),
                    """
                    function f(bar)
                        return Base.bar(bar)
                    end
                    """,
                ),
                (
                    read(joinpath(root, "test/corpus/moved_definition_fp_signature_kwarg.jl"), String),
                    """
                    function f(x; other = true)
                        return x
                    end
                    """,
                ),
                (
                    read(joinpath(root, "test/corpus/moved_definition_fp_global_name.jl"), String),
                    """
                    function f()
                        global G2 = 1
                        return G2
                    end
                    """,
                ),
            )
            fp_a, fp_b = _fingerprint_pair(a, b)
            @test fp_a != fp_b
        end
    end

    @testset "diff: interface literal shapes produce 0 moved-definition hits" begin
        scenarios = [
            (
                "field access",
                "src/a.jl",
                read(joinpath(root, "test/corpus/moved_definition_fp_field_access.jl"), String),
                "src/b.jl",
                """
                function b(p)
                    return cs.p
                end
                """,
            ),
            (
                "call keyword semicolon",
                "src/a.jl",
                read(joinpath(root, "test/corpus/moved_definition_fp_call_kwarg.jl"), String),
                "src/b.jl",
                """
                function h(x)
                    return g(; p = 1)
                end
                """,
            ),
            (
                "call keyword comma",
                "src/a.jl",
                read(joinpath(root, "test/corpus/moved_definition_fp_call_kwarg_comma.jl"), String),
                "src/b.jl",
                """
                function h(x)
                    return g(1, p = 1)
                end
                """,
            ),
            (
                "comprehension body free name",
                "src/a.jl",
                read(joinpath(root, "test/corpus/moved_definition_fp_comprehension_body.jl"), String),
                "src/b.jl",
                """
                function h()
                    return [G2 for i in a]
                end
                """,
            ),
            (
                "tuple rhs free names",
                "src/a.jl",
                read(joinpath(root, "test/corpus/moved_definition_fp_tuple_rhs.jl"), String),
                "src/b.jl",
                """
                function h()
                    t = (H1, H2)
                    return t
                end
                """,
            ),
            (
                "signature keyword",
                "src/a.jl",
                read(joinpath(root, "test/corpus/moved_definition_fp_signature_kwarg.jl"), String),
                "src/b.jl",
                """
                function f(x; other = true)
                    return x
                end
                """,
            ),
        ]
        for (_, path_a, body_a, path_b, body_b) in scenarios
            dir = abspath(mktempdir())
            try
                init_git_repo!(dir)
                write(joinpath(dir, ".AgentRuleLint.jl.toml"), moved_def_cfg())
                mkpath(joinpath(dir, "src"))
                write(joinpath(dir, path_a), body_a)
                write(joinpath(dir, path_b), "# placeholder\n")
                git_commit_all!(dir, "base")
                write(joinpath(dir, path_a), "# removed\n")
                write(joinpath(dir, path_b), body_b)
                git_commit_all!(dir, "head")
                @test isempty(_moved_diff_hits!(dir))
            finally
                rm(dir, recursive = true, force = true)
            end
        end
    end

    @testset "binding sites rename consistently" begin
        pairs = [
            (
                "function f(xs)\n    for u in xs\n        return u\n    end\nend",
                "function f(xs)\n    for v in xs\n        return v\n    end\nend",
            ),
            (
                "function f(xs)\n    return map(x -> x, xs)\nend",
                "function f(xs)\n    return map(y -> y, xs)\nend",
            ),
            (
                "function f(p)\n    open(p, \"w\") do io\n        return io\n    end\nend",
                "function f(p)\n    open(p, \"w\") do h\n        return h\n    end\nend",
            ),
            (
                "function f()\n    try\n    catch err\n        return err\n    end\nend",
                "function f()\n    try\n    catch e\n        return e\n    end\nend",
            ),
            (
                "function f(a)\n    u, v = a\n    return u\nend",
                "function f(a)\n    x, y = a\n    return x\nend",
            ),
            (
                "function f(xs)\n    return [x for x in xs]\nend",
                "function f(xs)\n    return [y for y in xs]\nend",
            ),
            (
                "function f(xs)\n    return [i * 2 for i in xs]\nend",
                "function f(xs)\n    return [k * 2 for k in xs]\nend",
            ),
            (
                "function f(a)\n    return [[i * j for j in a] for i in a]\nend",
                "function f(a)\n    return [[p * q for q in a] for p in a]\nend",
            ),
            (
                "function f(x::Vector{T}) where {T}\n    return T\nend",
                "function f(x::Vector{U}) where {U}\n    return U\nend",
            ),
            (
                "function f() where {K,V}\n    return (K, V)\nend",
                "function f() where {A,B}\n    return (A, B)\nend",
            ),
            (
                "function f(x::T) where {T}\n    return 1\nend",
                "function f(x::U) where {U}\n    return 1\nend",
            ),
            (
                "function f(x::T) where T\n    return 1\nend",
                "function f(x::U) where U\n    return 1\nend",
            ),
            (
                "function f(a)\n    t = a + 1\n    return t\nend",
                "function f(a)\n    s = a + 1\n    return s\nend",
            ),
        ]
        for (a, b) in pairs
            @test _fingerprint_pair(a, b) |> x -> x[1] == x[2]
        end
    end

    function _binding_rule_patch_mismatch(
            patches::Vector{<:Tuple{String, String}},
            src_a::String,
            src_b::String,
        )
        tmp = mktempdir()
        try
            cp(root, tmp; force = true)
            path = joinpath(tmp, "src", "syntax", "definition_compare.jl")
            orig = read(path, String)
            for (needle, replacement) in patches
                occursin(needle, orig) || error("binding revert needle missing: $needle")
                orig = replace(orig, needle => replacement; count = 1)
            end
            write(path, orig)
            cmd = Cmd(
                [
                    Base.julia_cmd().exec...,
                    "--startup-file=no",
                    "--compiled-modules=no",
                    "--project=$(tmp)",
                    "-e",
                    """
                    using AgentRuleLint
                    fp(s) = begin
                        t = AgentRuleLint.parse_source(s)
                        d = AgentRuleLint.collect_toplevel_definitions(t, AgentRuleLint.normalize_source(s))
                        AgentRuleLint.definition_fingerprint(d[1])
                    end
                    exit(fp($(repr(src_a))) == fp($(repr(src_b))) ? 1 : 0)
                    """,
                ],
            )
            proc = run(ignorestatus(cmd))
            proc.exitcode == 0
        finally
            rm(tmp, recursive = true, force = true)
        end
    end

    @testset "binding rules required (revert probes)" begin
        probes = [
            (
                "for loop",
                [("pk == \"in\" && idx == 1 && return :bind", "pk == \"in\" && idx == 1 && return :ref")],
                "function f(xs)\n    for u in xs\n        return u\n    end\nend",
                "function f(xs)\n    for v in xs\n        return v\n    end\nend",
            ),
            (
                "arrow closure",
                [("bind_container = pk == \"do\" || pk == \"->\"", "bind_container = pk == \"do\"")],
                "function f(xs)\n    return map(x -> x, xs)\nend",
                "function f(xs)\n    return map(y -> y, xs)\nend",
            ),
            (
                "do block",
                [("bind_container = pk == \"do\" || pk == \"->\"", "bind_container = pk == \"->\"")],
                "function f(p)\n    open(p, \"w\") do io\n        return io\n    end\nend",
                "function f(p)\n    open(p, \"w\") do h\n        return h\n    end\nend",
            ),
            (
                "catch",
                [
                    (
                        "pk == \"catch\" && syntax_kind(child) == KIdentifier && return :bind",
                        "pk == \"catch\" && syntax_kind(child) == KIdentifier && return :ref",
                    ),
                ],
                "function f()\n    try\n    catch err\n        return err\n    end\nend",
                "function f()\n    try\n    catch e\n        return e\n    end\nend",
            ),
            (
                "tuple destructure",
                [("tup_idx == 1 && return :bind", "return :ref")],
                "function f(a)\n    u, v = a\n    return u\nend",
                "function f(a)\n    x, y = a\n    return x\nend",
            ),
            (
                "comprehension loop",
                [
                    (
                        "pk == \"generator\" && _prebind_generator_loop_var!(node, pos, src, ctx)",
                        "# generator prebind disabled",
                    ),
                ],
                "function f(xs)\n    return [i * 2 for i in xs]\nend",
                "function f(xs)\n    return [k * 2 for k in xs]\nend",
            ),
            (
                "nested comprehension loop",
                [
                    (
                        "pk == \"generator\" && _prebind_generator_loop_var!(node, pos, src, ctx)",
                        "# generator prebind disabled",
                    ),
                ],
                "function f(a)\n    return [[i * j for j in a] for i in a]\nend",
                "function f(a)\n    return [[p * q for q in a] for p in a]\nend",
            ),
            (
                "where prebind (type in body)",
                [
                    (
                        "function _prebind_where_type_params!(node::GreenNode, pos::Int, src::AbstractString, ctx::_FingerprintCtx)\n    for (c, cp) in _child_positions(node, pos)[1]",
                        "function _prebind_where_type_params!(node::GreenNode, pos::Int, src::AbstractString, ctx::_FingerprintCtx)\n    return nothing\n    for (c, cp) in _child_positions(node, pos)[1]",
                    ),
                ],
                "function f(x::Vector{T}) where {T}\n    return T\nend",
                "function f(x::Vector{U}) where {U}\n    return U\nend",
            ),
            (
                "where prebind (multi param)",
                [
                    (
                        "function _prebind_where_type_params!(node::GreenNode, pos::Int, src::AbstractString, ctx::_FingerprintCtx)\n    for (c, cp) in _child_positions(node, pos)[1]",
                        "function _prebind_where_type_params!(node::GreenNode, pos::Int, src::AbstractString, ctx::_FingerprintCtx)\n    return nothing\n    for (c, cp) in _child_positions(node, pos)[1]",
                    ),
                ],
                "function f() where {K,V}\n    return (K, V)\nend",
                "function f() where {A,B}\n    return (A, B)\nend",
            ),
            (
                "assigned local",
                [
                    (
                        "        in_const && return :literal\n        return :bind",
                        "        in_const && return :literal\n        return :ref",
                    ),
                ],
                "function f(a)\n    t = a + 1\n    return t\nend",
                "function f(a)\n    s = a + 1\n    return s\nend",
            ),
        ]
        for (label, patches, src_a, src_b) in probes
            @testset "$label" begin
                @test _binding_rule_patch_mismatch(patches, src_a, src_b)
            end
        end
    end

    @testset "nested comprehension move across files" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), moved_def_cfg())
            mkpath(joinpath(dir, "src"))
            write(
                joinpath(dir, "src", "a.jl"),
                "function f(a)\n    return [[i * j for j in a] for i in a]\nend\n",
            )
            write(joinpath(dir, "src", "b.jl"), "# pad\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "src", "a.jl"), "# gone\n")
            write(
                joinpath(dir, "src", "b.jl"),
                "function f(a)\n    return [[p * q for q in a] for p in a]\nend\n",
            )
            git_commit_all!(dir, "head")
            hits = _moved_diff_hits!(dir)
            @test length(hits) == 1
            @test occursin("with the same normalized syntax tree", hits[1].message)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "known limit: filtered comprehension move is not matched" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), moved_def_cfg())
            mkpath(joinpath(dir, "src"))
            write(
                joinpath(dir, "src", "a.jl"),
                "function f(xs)\n    return [i * 2 for i in xs if i > 1]\nend\n",
            )
            write(joinpath(dir, "src", "b.jl"), "# pad\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "src", "a.jl"), "# gone\n")
            write(
                joinpath(dir, "src", "b.jl"),
                "function f(xs)\n    return [k * 2 for k in xs if k > 1]\nend\n",
            )
            git_commit_all!(dir, "head")
            @test isempty(_moved_diff_hits!(dir))
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "known limit: renamed const is not matched on diff" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), moved_def_cfg())
            mkpath(joinpath(dir, "src"))
            write(joinpath(dir, "src", "c.jl"), "const FOO = 1\n")
            write(joinpath(dir, "src", "d.jl"), "# pad\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "src", "c.jl"), "# gone\n")
            write(joinpath(dir, "src", "d.jl"), "const BAR = 1\n")
            git_commit_all!(dir, "head")
            @test isempty(_moved_diff_hits!(dir))
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "overload moves across files while sibling overload stays" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), moved_def_cfg())
            mkpath(joinpath(dir, "src"))
            write(
                joinpath(dir, "src", "a.jl"),
                """
                function foo(x::String)
                    return x
                end
                function foo(x::Int)
                    return x
                end
                """,
            )
            write(joinpath(dir, "src", "b.jl"), "# pad\n")
            git_commit_all!(dir, "base")
            write(
                joinpath(dir, "src", "a.jl"),
                """
                function foo(x::String)
                    return x
                end
                """,
            )
            write(
                joinpath(dir, "src", "b.jl"),
                """
                function foo(x::Int)
                    return x
                end
                """,
            )
            git_commit_all!(dir, "head")
            hits = _moved_diff_hits!(dir)
            @test length(hits) == 1
            @test occursin("foo", hits[1].message)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "rename-pair message helper" begin
        pairs = [("src/a.jl", "src/b.jl")]
        msg = AgentRuleLint._moved_definition_message(
            "src/a.jl",
            "old_binding",
            "src/b.jl",
            "new_binding",
            false,
            pairs,
        )
        @test occursin("src/a.jl", msg)
        @test occursin("src/b.jl", msg)
        @test occursin("renamed across", msg)
    end

    @testset "diff git rename pairs" begin
        run_mv = AgentRuleLint.run_git_cmd

        @testset "pure rename with identical content: no findings" begin
            dir = abspath(mktempdir())
            try
                init_git_repo!(dir)
                write(joinpath(dir, ".AgentRuleLint.jl.toml"), moved_def_cfg("deny"))
                mkpath(joinpath(dir, "src"))
                write(
                    joinpath(dir, "src", "a.jl"),
                    """
                    function first_fn(x)
                        return x + 1
                    end
                    function second_fn(y)
                        return y + 2
                    end
                    """,
                )
                git_commit_all!(dir, "base")
                run_mv(dir, "mv", "src/a.jl", "src/b.jl"; cwd = dir)
                git_commit_all!(dir, "rename")
                @test isempty(_moved_diff_hits!(dir))
            finally
                rm(dir, recursive = true, force = true)
            end
        end

        @testset "rename plus one function edited: unchanged defs not reported" begin
            dir = abspath(mktempdir())
            try
                init_git_repo!(dir)
                write(joinpath(dir, ".AgentRuleLint.jl.toml"), moved_def_cfg("deny"))
                mkpath(joinpath(dir, "src"))
                write(
                    joinpath(dir, "src", "a.jl"),
                    """
                    function keep_fn(x)
                        return x
                    end
                    function tweak_fn(y)
                        return y + 1
                    end
                    """,
                )
                git_commit_all!(dir, "base")
                run_mv(dir, "mv", "src/a.jl", "src/b.jl"; cwd = dir)
                git_commit_all!(dir, "rename")
                replace_file = read(joinpath(dir, "src", "b.jl"), String)
                replace_file = replace(
                    replace_file,
                    "function tweak_fn(y)\n    return y + 1\nend" =>
                        "function tweak_fn(y)\n    return y + 2\nend",
                )
                write(joinpath(dir, "src", "b.jl"), replace_file)
                git_commit_all!(dir, "edit")
                hits = _moved_diff_hits!(dir)
                tweak = filter(d -> occursin("tweak_fn", d.message), hits)
                @test isempty(tweak)
            finally
                rm(dir, recursive = true, force = true)
            end
        end

        @testset "rename plus one function moved out to a third file" begin
            dir = abspath(mktempdir())
            try
                init_git_repo!(dir)
                write(joinpath(dir, ".AgentRuleLint.jl.toml"), moved_def_cfg("deny"))
                mkpath(joinpath(dir, "src"))
                write(
                    joinpath(dir, "src", "a.jl"),
                    """
                    function stay_fn(x)
                        return x
                    end
                    function leave_fn(y)
                        return y + 1
                    end
                    """,
                )
                mkpath(joinpath(dir, "lib"))
                write(joinpath(dir, "lib", "c.jl"), "# pad\n")
                git_commit_all!(dir, "base")
                run_mv(dir, "mv", "src/a.jl", "src/b.jl"; cwd = dir)
                git_commit_all!(dir, "rename")
                b_txt = read(joinpath(dir, "src", "b.jl"), String)
                b_txt = replace(
                    b_txt,
                    """
                    function leave_fn(y)
                        return y + 1
                    end
                    """ => "",
                )
                write(joinpath(dir, "src", "b.jl"), b_txt)
                write(
                    joinpath(dir, "lib", "c.jl"),
                    """
                    function moved_out_fn(z)
                        return z + 1
                    end
                    """,
                )
                git_commit_all!(dir, "move out")
                hits = _moved_diff_hits!(dir)
                @test length(hits) == 1
                @test occursin("leave_fn", hits[1].message)
                @test occursin("moved_out_fn", hits[1].message)
                @test occursin("src/a.jl", hits[1].message) || hits[1].path == "lib/c.jl"
            finally
                rm(dir, recursive = true, force = true)
            end
        end

        @testset "rename plus one function renamed inside the pair" begin
            dir = abspath(mktempdir())
            try
                init_git_repo!(dir)
                write(joinpath(dir, ".AgentRuleLint.jl.toml"), moved_def_cfg("deny"))
                mkpath(joinpath(dir, "src"))
                write(
                    joinpath(dir, "src", "a.jl"),
                    """
                    function stable_fn(x)
                        return x
                    end
                    function old_binding(y)
                        return y + 1
                    end
                    """,
                )
                git_commit_all!(dir, "base")
                run_mv(dir, "mv", "src/a.jl", "src/b.jl"; cwd = dir)
                git_commit_all!(dir, "rename path")
                b_txt = read(joinpath(dir, "src", "b.jl"), String)
                b_txt = replace(b_txt, "function old_binding(y)" => "function new_binding(y)")
                write(joinpath(dir, "src", "b.jl"), b_txt)
                git_commit_all!(dir, "rename fn")
                hits = _moved_diff_hits!(dir)
                rename_hits = filter(
                    d -> occursin("old_binding", d.message) && occursin("new_binding", d.message),
                    hits,
                )
                @test length(rename_hits) == 1
                @test occursin("same file, renamed", rename_hits[1].message)
                @test rename_hits[1].path == "src/b.jl"
            finally
                rm(dir, recursive = true, force = true)
            end
        end

        @testset "function deleted from a third file reappearing in the renamed file" begin
            dir = abspath(mktempdir())
            try
                init_git_repo!(dir)
                write(joinpath(dir, ".AgentRuleLint.jl.toml"), moved_def_cfg("deny"))
                mkpath(joinpath(dir, "src"))
                write(
                    joinpath(dir, "src", "a.jl"),
                    """
                    function anchor_fn(x)
                        return x
                    end
                    """,
                )
                write(
                    joinpath(dir, "src", "donor.jl"),
                    """
                    function donor_fn(p)
                        return p + 3
                    end
                    """,
                )
                git_commit_all!(dir, "base")
                run_mv(dir, "mv", "src/a.jl", "src/b.jl"; cwd = dir)
                git_commit_all!(dir, "rename")
                write(joinpath(dir, "src", "donor.jl"), "# gone\n")
                b_txt = read(joinpath(dir, "src", "b.jl"), String)
                write(
                    joinpath(dir, "src", "b.jl"),
                    b_txt *
                    """

                    function grafted_fn(p)
                        return p + 3
                    end
                    """,
                )
                git_commit_all!(dir, "graft")
                hits = _moved_diff_hits!(dir)
                graft = filter(
                    d -> occursin("donor_fn", d.message) && occursin("grafted_fn", d.message),
                    hits,
                )
                @test length(graft) == 1
            finally
                rm(dir, recursive = true, force = true)
            end
        end

        @testset "file copy (C) keeps cross-path matching" begin
            events = [
                AgentRuleLint.DiffPathEvent('C', "src/clone.jl", "src/orig.jl"),
            ]
            @test isempty(AgentRuleLint._moved_definition_git_rename_pairs(events))
            payload = "C100\0src/orig.jl\0src/clone.jl\0"
            parsed = AgentRuleLint._parse_diff_path_events_payload(payload)
            @test only(parsed).status == 'C'
        end

        @testset "rename event without old_path is fail-closed" begin
            pairs = AgentRuleLint._moved_definition_git_rename_pairs([
                AgentRuleLint.DiffPathEvent('R', "src/b.jl", ""),
            ])
            @test isempty(pairs)
        end

        @testset "duplicate identical definitions: one finding remains" begin
            pairs = [("src/a.jl", "src/b.jl")]
            tree = AgentRuleLint.parse_source("function twin_fn(x)\n    return x\nend\n")
            src = AgentRuleLint.normalize_source("function twin_fn(x)\n    return x\nend\n")
            defs = AgentRuleLint.collect_toplevel_definitions(tree, src)
            def = defs[1]
            removed_all = [("src/a.jl", def), ("src/a.jl", def)]
            added_all = [("src/b.jl", def, src)]
            budgets = AgentRuleLint._moved_definition_exact_rename_suppress_budgets(
                removed_all,
                added_all,
                pairs,
            )
            @test budgets[("src/a.jl", "src/b.jl", "twin_fn", AgentRuleLint.definition_fingerprint(def))] == 1
            suppress = Dict(budgets)
            @test AgentRuleLint._moved_definition_try_exact_rename_suppress!(
                suppress,
                "src/a.jl",
                "twin_fn",
                AgentRuleLint.definition_fingerprint(def),
                "src/b.jl",
                "twin_fn",
                AgentRuleLint.definition_fingerprint(def),
            )
            @test !AgentRuleLint._moved_definition_try_exact_rename_suppress!(
                suppress,
                "src/a.jl",
                "twin_fn",
                AgentRuleLint.definition_fingerprint(def),
                "src/b.jl",
                "twin_fn",
                AgentRuleLint.definition_fingerprint(def),
            )
        end
    end

    @testset "preset inactive: no hits" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                """
                agentrulelint_version = \"$(ver)\"
                """,
            )
            mkpath(joinpath(dir, "src"))
            write(joinpath(dir, "src", "a.jl"), _HELPER_BODY)
            mkpath(joinpath(dir, "lib"))
            write(joinpath(dir, "lib", "b.jl"), "1\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "src", "a.jl"), "# rm\n")
            write(
                joinpath(dir, "lib", "b.jl"),
                """
                function _report_json_str(x)
                    return JSON.json(x)
                end
                """,
            )
            git_commit_all!(dir, "move")
            res = cd(dir) do
                AgentRuleLint.check(dir; diff_base = "HEAD^1")
            end
            hits = filter(d -> d.rule_id == "moved-definition", res.violations)
            @test isempty(hits)
        finally
            rm(dir, recursive = true, force = true)
        end
    end
end
