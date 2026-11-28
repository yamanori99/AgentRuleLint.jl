# `protected-paths` diff-scoped span and message excerpts (#146 item 2).

const RULE = "protected-paths"

@testset "protected-paths diff excerpt" begin

    function base_cfg(extra = "")
        ver = agentrulelint_version_pin()
        return """
        agentrulelint_version = \"$(ver)\"

        [rules.protected-paths]
        level = \"forbid\"
        $extra
        """
    end

    function protected_hits(res)
        return filter(
            d ->
                d.rule_id == RULE && !d.suppressed &&
                    d.expect_status != AgentRuleLint.ExpectStatus.FULFILLED &&
                    d.level != AgentRuleLint.Level.ALLOW,
            res.violations,
        )
    end

    function hit_for(res, path::AbstractString)
        hits = filter(h -> h.path == path, protected_hits(res))
        length(hits) == 1 || error("expected one hit for $path, got $(length(hits))")
        return first(hits)
    end

    @testset "middle change span and ranges" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg())
            write(joinpath(dir, ".JETLSConfig.toml"), "line1\nline2\nline3\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, ".JETLSConfig.toml"), "line1\nchanged\nline3\n")
            git_commit_all!(dir, "mid")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                h = hit_for(res, ".JETLSConfig.toml")
                @test h.span.start_line == 2
                @test occursin("; changed lines 2 (+1 -1)", h.message)
                @test occursin("; removed: line2", h.message)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "two hunks and +N more" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg())
            lines = join(["L$i\n" for i in 1:12], "")
            write(joinpath(dir, ".JETLSConfig.toml"), lines)
            git_commit_all!(dir, "base")
            new_lines = copy(split(lines, '\n'; keepempty = false))
            for i in (2, 4, 6, 8, 10, 12)
                new_lines[i] = "chg$i"
            end
            write(joinpath(dir, ".JETLSConfig.toml"), join(new_lines, '\n') * "\n")
            git_commit_all!(dir, "six edits")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                h = hit_for(res, ".JETLSConfig.toml")
                @test occursin(", +1 more", h.message)
                @test occursin("(+6 -6)", h.message)
                @test h.span.start_line == 2
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "deletion-only hunk" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg())
            write(joinpath(dir, ".JETLSConfig.toml"), "a = 1\nremove = 2\nc = 3\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, ".JETLSConfig.toml"), "a = 1\nc = 3\n")
            git_commit_all!(dir, "del")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                h = hit_for(res, ".JETLSConfig.toml")
                @test h.span.start_line == 2
                @test occursin("; changed lines 2 (+0 -1)", h.message)
                @test occursin("; removed: remove = 2", h.message)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "change at end of file" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg())
            write(joinpath(dir, ".JETLSConfig.toml"), "a = 1\nb = 2\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, ".JETLSConfig.toml"), "a = 1\nz = 9\n")
            git_commit_all!(dir, "tail")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                h = hit_for(res, ".JETLSConfig.toml")
                @test h.span.start_line == 2
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "added file stays line 1" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg())
            git_commit_all!(dir, "base")
            write(joinpath(dir, ".JETLSConfig.toml"), "new = 1\n")
            git_commit_all!(dir, "add")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                h = hit_for(res, ".JETLSConfig.toml")
                @test h.span == AgentRuleLint.Span(1, 1, 1, 1)
                @test !occursin("changed lines", h.message)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "deleted file (+0 -D)" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg())
            write(joinpath(dir, ".JETLSConfig.toml"), "a = 1\nb = 2\n")
            git_commit_all!(dir, "base")
            rm(joinpath(dir, ".JETLSConfig.toml"))
            git_commit_all!(dir, "del")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                h = hit_for(res, ".JETLSConfig.toml")
                @test occursin("; changed lines (+0 -2)", h.message)
                @test h.span == AgentRuleLint.Span(1, 1, 1, 1)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "CRLF and long removed excerpt cap" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg())
            long = "x" ^ 200
            write(joinpath(dir, ".JETLSConfig.toml"), "a = 1\r\n$(long)\r\nc = 3\r\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, ".JETLSConfig.toml"), "a = 1\r\nc = 3\r\n")
            git_commit_all!(dir, "del")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                h = hit_for(res, ".JETLSConfig.toml")
                cap = AgentRuleLint.AGENT_EXCERPT_CAP
                m = match(r"; removed: (.+)$", h.message)
                m !== nothing || error("missing removed excerpt")
                excerpt = m.captures[1]
                @test Base.Unicode.textwidth(excerpt) <= cap
                @test h.span.start_line == 2
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "human agent json lines one case" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg())
            write(joinpath(dir, ".JETLSConfig.toml"), "a = 1\nkeep\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, ".JETLSConfig.toml"), "a = 1\nedit\n")
            git_commit_all!(dir, "chg")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                h = hit_for(res, ".JETLSConfig.toml")
                src = read(joinpath(dir, ".JETLSConfig.toml"), String)
                plain = IOContext(IOBuffer(), :color => false)
                human = AgentRuleLint.format_human(res; root = dir, io = plain)
                @test occursin(".JETLSConfig.toml:2:", human)
                @test occursin("edit", human)
                agent = AgentRuleLint.format_agent(res; root = dir)
                @test occursin("HIT .JETLSConfig.toml:2:", agent)
                @test occursin("edit", agent)
                json = AgentRuleLint.format_json(res)
                rec = nothing
                for line in split(strip(json), '\n'; keepempty = false)
                    obj = JSON.parse(line)
                    obj["type"] == "diagnostic" &&
                        obj["rule_id"] == RULE &&
                        obj["path"] == ".JETLSConfig.toml" &&
                        (rec = obj; break)
                end
                rec !== nothing || error("missing protected-paths json diagnostic")
                @test rec["path"] == ".JETLSConfig.toml"
                @test rec["span"]["start_line"] == 2
                @test occursin("changed lines", rec["message"])
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "other rule fingerprints unchanged on fixed fixture" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                """
                agentrulelint_version = \"$(agentrulelint_version_pin())\"

                [[project_rules]]
                id = \"diff-literal\"
                level = \"deny\"
                paths = [\"**\"]
                forbid_literals = [\"FIXED_FP_TOKEN\"]
                intent = \"\"
                do_not = \"\"
                """,
            )
            write(joinpath(dir, "probe.jl"), "x = \"SAFE\"\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "probe.jl"), "x = \"FIXED_FP_TOKEN\"\n")
            write(joinpath(dir, ".JETLSConfig.toml"), "flag = 1\n")
            git_commit_all!(dir, "chg")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                lit = filter(d -> d.rule_id == "project/diff-literal", res.violations)
                @test length(lit) == 1
                # From `origin/main` at 302b35d on this fixture (recompute if fixture changes).
                @test first(lit).fingerprint == "v1:73278a5c833f753dfc090a55cee8c6b369dbf44b"
                prot = filter(d -> d.rule_id == RULE, res.violations)
                @test length(prot) == 1
                @test first(prot).fingerprint != "v1:796edc86493983ecfb520ae697684b22fcf77c7a"
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end
end