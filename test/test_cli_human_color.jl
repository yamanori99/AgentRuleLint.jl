@testset "cli human color E2E" begin
    esc = string(Char(0x1b), '[')
    corpus = joinpath("test", "corpus", "split_string.jl")

    mktemp() do path, io
        redirect_stdout(io) do
            code = cd(ROOT) do
                AgentRuleLint.cli_main(["check", corpus, "--format", "human", "--color", "never"])
            end
            @test code == 1
        end
        flush(io)
        never_out = read(path, String)
        @test !occursin(esc, never_out)
        @test occursin("Must fix:", never_out)
    end

    withenv("NO_COLOR" => "1") do
        mktemp() do path, io
            redirect_stdout(io) do
                code = cd(ROOT) do
                    AgentRuleLint.cli_main(["check", corpus, "--format", "human"])
                end
                @test code == 1
            end
            flush(io)
            no_color_out = read(path, String)
            @test !occursin(esc, no_color_out)
        end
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

    if isatty(stdout)
        mktemp() do path, io
            redirect_stdout(io) do
                withenv("NO_COLOR" => nothing) do
                    code = cd(ROOT) do
                        AgentRuleLint.cli_main(["check", corpus, "--format", "human", "--color", "always"])
                    end
                    @test code == 1
                end
            end
            flush(io)
            always_out = read(path, String)
            @test occursin(esc, always_out) || occursin("Must fix:", always_out)
        end
    end
end
