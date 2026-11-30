@testset "cli human color E2E" begin
    esc = string(Char(0x1b), '[')
    corpus = joinpath("test", "corpus", "split_string.jl")

    function capture_cli_main(args)
        out = ""
        mktemp() do path, io
            redirect_stdout(io) do
                code = cd(ROOT) do
                    AgentRuleLint.cli_main(args)
                end
                @test code == 1
            end
            flush(io)
            out = read(path, String)
        end
        return out
    end

    never_out = capture_cli_main(["check", corpus, "--format", "human", "--color", "never"])
    @test !occursin(esc, never_out)

    withenv("NO_COLOR" => "1") do
        no_color_out = capture_cli_main(["check", corpus, "--format", "human", "--color", "auto"])
        @test !occursin(esc, no_color_out)
        plain_never = AgentRuleLint.strip_ansi(never_out)
        plain_no_color = AgentRuleLint.strip_ansi(no_color_out)
        @test plain_never == plain_no_color
    end

    withenv("NO_COLOR" => nothing) do
        always_out = capture_cli_main(["check", corpus, "--format", "human", "--color", "always"])
        @test occursin(esc, always_out)
        plain_always = AgentRuleLint.strip_ansi(always_out)
        @test plain_always == AgentRuleLint.strip_ansi(never_out)
    end

    @testset "library color resolve" begin
        res = AgentRuleLint.check(ROOT; paths = [corpus])
        plain = AgentRuleLint.format_human(res; root = ROOT, io = IOContext(IOBuffer(), :color => false))
        withenv("NO_COLOR" => "1") do
            @test AgentRuleLint._cli_respects_no_color()
            io = AgentRuleLint.resolve_cli_color(IOBuffer(), :auto; respect_no_color = true)
            forced = AgentRuleLint.format_human(res; root = ROOT, io = io)
            @test forced == plain
            io_never = AgentRuleLint.resolve_cli_color(IOBuffer(), :never)
            forced2 = AgentRuleLint.format_human(res; root = ROOT, io = io_never)
            @test forced2 == plain
        end
    end
end
