using AgentRuleLint
using Test

# ROOT comes from ParallelTestRunner init_code in test/runtests.jl.

function violation_fps(res::AgentRuleLint.CheckResult, pred)
    return [d.fingerprint for d in res.violations if pred(d)]
end

function sole_fp(res::AgentRuleLint.CheckResult, pred)
    fps = violation_fps(res, pred)
    length(fps) == 1 || error("expected one fingerprint, got $(length(fps))")
    return only(fps)
end

function _git_commit_scratch!(scratch::AbstractString)
    run_git_cmd(scratch, "add", "-A"; cwd = scratch)
    run(
        setenv(
            Cmd(
                [
                    "git",
                    "-C",
                    scratch,
                    "-c",
                    "commit.gpgsign=false",
                    "commit",
                    "-q",
                    "-m",
                    "snap",
                    "--allow-empty",
                ]
            );
            dir = scratch,
        ),
    )
    return nothing
end

function _init_scratch_git!(scratch::AbstractString)
    run_git_cmd(scratch, "init", "-q", "-b", "main"; cwd = scratch)
    run_git_cmd(scratch, "config", "user.email", "agentrulelint@test"; cwd = scratch)
    run_git_cmd(scratch, "config", "user.name", "agentrulelint"; cwd = scratch)
    _git_commit_scratch!(scratch)
    return nothing
end

function _fingerprint_scratch_root()
    scratch = mktempdir()
    for name in (AgentRuleLint.CONFIG_FILENAME, "Project.toml", "Manifest.toml")
        cp(joinpath(ROOT, name), joinpath(scratch, name))
    end
    corpus_dst = joinpath(scratch, "test", "corpus")
    mkpath(corpus_dst)
    cp(
        joinpath(ROOT, "test", "corpus", "fingerprint_multiline_span.jl"),
        joinpath(corpus_dst, "fingerprint_multiline_span.jl")
    )
    _init_scratch_git!(scratch)
    return scratch
end

@testset "diagnostic fingerprint stability (line-independent)" begin
    corpus_tmp = joinpath("test", "corpus", "fingerprint_tmp")
    project_rel = joinpath(corpus_tmp, "project_hit.jl")
    expect_rel = joinpath(corpus_tmp, "expect_hit.jl")
    scratch = _fingerprint_scratch_root()

    function write_and_check(rel::AbstractString, content::AbstractString)
        abs = joinpath(scratch, rel)
        mkpath(dirname(abs))
        write(abs, content)
        return AgentRuleLint.check(scratch; paths = [rel])
    end

    try
        mkpath(joinpath(scratch, corpus_tmp))

        @testset "project rule: blank lines above do not change fingerprint" begin
            base = "hit = \"INTERNAL_CODENAME\"\n"
            shifted = "\n\nunrelated = 1\n\n" * base
            fp0 = sole_fp(
                write_and_check(project_rel, base),
                d -> d.rule_id == "project/no-internal-codename" && !d.suppressed,
            )
            fp1 = sole_fp(
                write_and_check(project_rel, shifted),
                d -> d.rule_id == "project/no-internal-codename" && !d.suppressed,
            )
            @test fp0 == fp1
        end

        @testset "project rule: changing hit code changes fingerprint" begin
            a = sole_fp(
                write_and_check(project_rel, "hit = \"INTERNAL_CODENAME\"\n"),
                d -> d.rule_id == "project/no-internal-codename" && !d.suppressed,
            )
            b = sole_fp(
                write_and_check(project_rel, "hit = \"INT\" * \"ERNAL_CODENAME\"\n"),
                d -> d.rule_id == "project/no-internal-codename" && !d.suppressed,
            )
            @test a != b
        end

        @testset "two identical hits: distinct and stable under insertions" begin
            base = "a = \"INTERNAL_CODENAME\"\nb = \"INTERNAL_CODENAME\"\n"
            mid = "a = \"INTERNAL_CODENAME\"\n\nx = 0\n\nb = \"INTERNAL_CODENAME\"\n"
            top = "\n\n" * base
            res0 = write_and_check(project_rel, base)
            fps0 = sort(
                violation_fps(
                    res0,
                    d -> d.rule_id == "project/no-internal-codename" && !d.suppressed,
                ),
            )
            @test length(fps0) == 2
            @test fps0[1] != fps0[2]
            fps_mid = sort(
                violation_fps(
                    write_and_check(project_rel, mid),
                    d -> d.rule_id == "project/no-internal-codename" && !d.suppressed,
                ),
            )
            @test fps0 == fps_mid
            fps_top = sort(
                violation_fps(
                    write_and_check(project_rel, top),
                    d -> d.rule_id == "project/no-internal-codename" && !d.suppressed,
                ),
            )
            @test fps0 == fps_top
        end

        @testset "whitespace-only reindent of anchor keeps fingerprint" begin
            loose = "  hit   =   \"INTERNAL_CODENAME\"  \n"
            tight = "hit = \"INTERNAL_CODENAME\"\n"
            fp_loose = sole_fp(
                write_and_check(project_rel, loose),
                d -> d.rule_id == "project/no-internal-codename" && !d.suppressed,
            )
            fp_tight = sole_fp(
                write_and_check(project_rel, tight),
                d -> d.rule_id == "project/no-internal-codename" && !d.suppressed,
            )
            @test fp_loose == fp_tight
        end

        @testset "expect-audit: blank lines above do not change fingerprint" begin
            base =
                "# agentrulelint-expect: project/no-internal-codename reason=\"x\"\n\nhit = \"INTERNAL_CODENAME\"\n"
            shifted = "\n\n\n" * base
            pred = d -> d.rule_id == "expect-audit" && occursin("blank line", d.message)
            fp0 = sole_fp(write_and_check(expect_rel, base), pred)
            fp1 = sole_fp(write_and_check(expect_rel, shifted), pred)
            @test fp0 == fp1
        end

        @testset "report resolves fingerprint after line shift" begin
            base = "hit = \"INTERNAL_CODENAME\"\n"
            shifted = "\n\n\n" * base
            fp = sole_fp(
                write_and_check(project_rel, base),
                d -> d.rule_id == "project/no-internal-codename" && !d.suppressed,
            )
            write_and_check(project_rel, shifted)
            _git_commit_scratch!(scratch)
            cd(scratch) do
                @test AgentRuleLint.cli_main(["report", fp]) == 0
            end
        end

        @testset "different path or rule_id yields different fingerprint" begin
            rel2 = joinpath(corpus_tmp, "other_path.jl")
            body = "hit = \"INTERNAL_CODENAME\"\n"
            fp1 = sole_fp(
                write_and_check(project_rel, body),
                d -> d.rule_id == "project/no-internal-codename" && !d.suppressed,
            )
            fp2 = sole_fp(
                write_and_check(rel2, body),
                d -> d.rule_id == "project/no-internal-codename" && !d.suppressed,
            )
            @test fp1 != fp2
            expect_bad = "# agentrulelint-expect: foo reason=\"\"\n"
            fp3 = sole_fp(
                write_and_check(expect_rel, expect_bad),
                d -> d.rule_id == "expect-audit",
            )
            @test fp1 != fp3
        end

        @testset "unicode project anchor: no internal error and stable fingerprint" begin
            uni_rel = joinpath(corpus_tmp, "unicode_project.jl")
            base = "x = \"INTERNAL_CODENAME🙂\"\n"
            shifted = "\n\n" * base
            res0 = write_and_check(uni_rel, base)
            @test res0.complete
            @test res0.exit_code == 1
            fp0 = sole_fp(
                res0,
                d -> d.rule_id == "project/no-internal-codename" && !d.suppressed,
            )
            res1 = write_and_check(uni_rel, shifted)
            @test res1.complete
            @test res1.exit_code == 1
            fp1 = sole_fp(
                res1,
                d -> d.rule_id == "project/no-internal-codename" && !d.suppressed,
            )
            @test fp0 == fp1
            out_abs = joinpath(scratch, corpus_tmp, "cli_out_fingerprint.txt")
            cd(scratch) do
                @test AgentRuleLint.cli_main(["check", uni_rel, "--output", out_abs]) == 1
            end
            @test isfile(out_abs)
        end

        @testset "unicode expect-audit comment: no internal error and stable fingerprint" begin
            uni_rel = joinpath(corpus_tmp, "unicode_expect.jl")
            base =
                "# agentrulelint-expect: project/no-internal-codename reason=\"⚠️🙂wide\"\n\nhit = \"INTERNAL_CODENAME\"\n"
            shifted = "\n" * base
            pred = d -> d.rule_id == "expect-audit" && occursin("blank line", d.message)
            res0 = write_and_check(uni_rel, base)
            @test res0.complete
            @test res0.exit_code == 1
            fp0 = sole_fp(res0, pred)
            res1 = write_and_check(uni_rel, shifted)
            @test res1.complete
            @test res1.exit_code == 1
            fp1 = sole_fp(res1, pred)
            @test fp0 == fp1
            alt =
                "# agentrulelint-expect: project/no-internal-codename reason=\"other-reason\"\n\nhit = \"INTERNAL_CODENAME\"\n"
            fp_alt = sole_fp(write_and_check(uni_rel, alt), pred)
            @test fp0 != fp_alt
            out_abs = joinpath(scratch, corpus_tmp, "cli_out_unicode.txt")
            cd(scratch) do
                @test AgentRuleLint.cli_main(["check", uni_rel, "--output", out_abs]) == 1
            end
            @test isfile(out_abs)
        end

        @testset "payload has no line-number field" begin
            d = only(
                filter(
                    x -> x.rule_id == "project/no-internal-codename" && !x.suppressed,
                    write_and_check(project_rel, "hit = \"INTERNAL_CODENAME\"\n").violations,
                ),
            )
            @test !occursin("|$(d.anchor_line)|", d.fingerprint)
            @test startswith(d.fingerprint, "v1:")
            @test length(d.fingerprint) > 4
        end

        @testset "UTF-8 slice fix does not change v1 for prior-stable anchors" begin
            base = "hit = \"INTERNAL_CODENAME\"\n"
            fp_ascii = sole_fp(
                write_and_check(project_rel, base),
                d -> d.rule_id == "project/no-internal-codename" && !d.suppressed,
            )
            fp_ascii2 = sole_fp(
                write_and_check(project_rel, base),
                d -> d.rule_id == "project/no-internal-codename" && !d.suppressed,
            )
            @test fp_ascii == fp_ascii2
            unicode_eol = "x = \"INTERNAL_CODENAME🙂\"\n"
            fp_eol = sole_fp(
                write_and_check(project_rel, unicode_eol),
                d -> d.rule_id == "project/no-internal-codename" && !d.suppressed,
            )
            @test startswith(fp_eol, "v1:")
        end

        @testset "UTF-8 end-column anchor fingerprint is stable" begin
            cfg = read(joinpath(scratch, AgentRuleLint.CONFIG_FILENAME), String) * """

                [[project_rules]]
                id = "unicode-literal-probe"
                level = "deny"
                paths = ["probe/**"]
                forbid_literals = ["TE🙂"]
                intent = "slice UTF-8 probe"
                do_not = "n/a"
                """
            write(joinpath(scratch, AgentRuleLint.CONFIG_FILENAME), cfg)
            mkpath(joinpath(scratch, "probe"))
            write(joinpath(scratch, "probe", "hit.md"), "prefix TE🙂ST suffix\n")
            res = AgentRuleLint.check(scratch; paths = ["probe/hit.md"])
            fp = sole_fp(res, d -> d.rule_id == "project/unicode-literal-probe")
            @test fp == "v1:558f5959dc9a21e6d09219a6ac165e664a94fcf3"
        end

        @testset "multi-line span uses multi-line anchor text branch" begin
            multi_rel = joinpath("test", "corpus", "fingerprint_multiline_span.jl")
            res = AgentRuleLint.check(scratch; paths = [multi_rel])
            hits = filter(
                d -> d.rule_id == "project/no-internal-codename" && !d.suppressed,
                res.violations,
            )
            @test !isempty(hits)
            d = first(hits)
            @test d.span.start_line != d.span.end_line
            @test startswith(d.fingerprint, "v1:")
            lines = String[String(l) for l in split(AgentRuleLint.normalize_source(read(joinpath(scratch, multi_rel), String)), '\n')]
            anchor = AgentRuleLint.violation_anchor_text(lines, d)
            @test !isempty(anchor)
            @test occursin("INTERNAL_CODENAME", anchor)
        end
    finally
        rm(scratch; force = true, recursive = true)
    end
end
