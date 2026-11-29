# Isolated DefaultTestSet probes: `@with_testset` without `finish` so Fail/Error
# stay off the parent suite (counts unchanged). Printing is suppressed.

function _digest_probe_testset(body, desc::AbstractString)
    ts = Test.DefaultTestSet(desc; failfast = false)
    Base.ScopedValues.@with Test.TESTSET_PRINT_ENABLE => false begin
        Test.@with_testset ts begin
            body()
        end
    end
    return ts
end

@testset "failure digest" begin
    @testset "lists Fail with file:line" begin
        ts = _digest_probe_testset("probe-fail") do
            @testset "inner" begin
                @test 1 == 2
            end
        end
        text = format_failure_digest(ts)
        @test startswith(text, FAILURE_DIGEST_MARKER)
        @test occursin("FAIL  probe-fail / inner  ", text)
        @test occursin("test/test_failure_digest.jl:", text)
        @test occursin("1 == 2", text)
        @test !occursin("no failures", text)
    end

    @testset "lists Error with file:line" begin
        ts = _digest_probe_testset("probe-error") do
            @test error("digest-probe-error")
        end
        text = format_failure_digest(ts)
        @test occursin("ERROR  probe-error  ", text)
        @test occursin("test/test_failure_digest.jl:", text)
        @test occursin("digest-probe-error", text)
    end

    @testset "clean testset prints no failures" begin
        ts = _digest_probe_testset("probe-clean") do
            return nothing
        end
        text = format_failure_digest(ts)
        @test text == FAILURE_DIGEST_MARKER * "\nno failures\n"
    end

    @testset "caps entries and counts the rest" begin
        ts = _digest_probe_testset("probe-cap") do
            for i in 1:51
                @test i == 0
            end
        end
        text = format_failure_digest(ts; max_entries = 50)
        @test occursin("... and 1 more (50 shown)", text)
        n_fail_lines = count(l -> startswith(l, "FAIL  "), split(text, '\n'))
        @test n_fail_lines == 50
    end

    @testset "digest builder failure prints unavailable" begin
        old_hook = _FAILURE_DIGEST_FORMAT_HOOK[]
        probe_dir = mktempdir()
        out_path = joinpath(probe_dir, "last_failures.txt")
        try
            _FAILURE_DIGEST_FORMAT_HOOK[] = () -> error("digest-probe-boom")
            ts = _digest_probe_testset("probe-unavailable") do
                @test 1 == 2
            end
            emit_failure_digest(ts; path = out_path)
            text = read(out_path, String)
            @test occursin("digest unavailable: digest-probe-boom", text)
            @test startswith(text, FAILURE_DIGEST_MARKER)
        finally
            _FAILURE_DIGEST_FORMAT_HOOK[] = old_hook
            rm(probe_dir, recursive = true, force = true)
        end
    end

    @testset "digest builder failure does not mask suite error" begin
        old_hook = _FAILURE_DIGEST_FORMAT_HOOK[]
        suite_err = ErrorException("suite-probe-error")
        probe_dir = mktempdir()
        out_path = joinpath(probe_dir, "last_failures.txt")
        try
            _FAILURE_DIGEST_FORMAT_HOOK[] = () -> error("digest-probe-boom")
            ts = _digest_probe_testset("probe-mask") do
                cur = Test.get_testset()
                Test.record(
                    cur,
                    Test.Pass(:test, :probe, nothing, nothing, LineNumberNode(@__LINE__, @__FILE__)),
                )
            end
            outcome = try
                try
                    throw(suite_err)
                catch err
                    err isa InterruptException && rethrow()
                    emit_failure_digest(ts; path = out_path)
                    rethrow()
                end
                :no_error
            catch err
                err == suite_err ? :rethrown : :wrong_error
            end
            @test outcome == :rethrown
        finally
            _FAILURE_DIGEST_FORMAT_HOOK[] = old_hook
            rm(probe_dir, recursive = true, force = true)
        end
    end
end
