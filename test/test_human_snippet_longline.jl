# Hermetic long-line protected-paths diff preview (#110 human layout).

const LONGLINE_GOLDEN_DIR = joinpath(ROOT, "test", "goldens", "human_snippet_longline")
const textwidth = Base.Unicode.textwidth

function longline_protected_cfg()
    ver = agentrulelint_version_pin()
    return """
    agentrulelint_version = \"$ver\"

    [rules.protected-paths]
    level = \"forbid\"
    paths = [
      { glob = \"schemas/**\", reason = \"Generated output and config contracts; do not hand-edit.\" },
    ]
    """
end

function setup_longline_repo!(dir::AbstractString)
    mkpath(joinpath(dir, "schemas"))
    write(joinpath(dir, ".AgentRuleLint.jl.toml"), longline_protected_cfg())
    padding = "x"^820
    line1 =
        "{\"description\": \"`.AgentRuleLint.jl.toml` parsed to JSON (TOML tables) for AgentRuleLint $padding\", \"type\": \"object\"}"
    write(joinpath(dir, "schemas", "config.schema.json"), line1 * "\n")
    init_git_repo!(dir)
    git_commit_all!(dir, "base")
    line2 = replace(line1, "AgentRuleLint" => "AgentRuleLint-EDITED")
    write(joinpath(dir, "schemas", "config.schema.json"), line2 * "\n")
    git_commit_all!(dir, "edit")
    return nothing
end

function protected_paths_section(text::AbstractString)
    lines = split(text, '\n'; keepempty = true)
    out = String[]
    grab = false
    for line in lines
        if startswith(AgentRuleLint.strip_ansi(line), "Needs owner approval:")
            grab = true
            continue
        end
        grab || continue
        if startswith(AgentRuleLint.strip_ansi(line), "Must fix:") ||
                startswith(AgentRuleLint.strip_ansi(line), "Explain one finding:")
            break
        end
        occursin("protected-paths", line) && push!(out, AgentRuleLint.strip_ansi(line))
        occursin("schemas/config.schema.json", line) && push!(out, AgentRuleLint.strip_ansi(line))
        startswith(strip(AgentRuleLint.strip_ansi(line)), "@@") && push!(out, AgentRuleLint.strip_ansi(line))
        startswith(strip(AgentRuleLint.strip_ansi(line)), "+") && push!(out, AgentRuleLint.strip_ansi(line))
        startswith(strip(AgentRuleLint.strip_ansi(line)), "-") && push!(out, AgentRuleLint.strip_ansi(line))
    end
    return join(out, '\n')
end

function assert_human_width_cap(text::AbstractString, cap::Int)
    for line in split(text, '\n'; keepempty = false)
        s = AgentRuleLint.strip_ansi(line)
        startswith(s, "FAILED (exit") && continue
        startswith(s, "PASSED (exit") && continue
        startswith(s, "AgentRuleLint v") && continue
        startswith(s, "Explain one finding:") && continue
        @test textwidth(s) <= cap
    end
    return nothing
end

@testset "human snippet longline protected-paths" begin
    @testset "hermetic repo diff preview goldens" begin
        AgentRuleLint.git_run_scope() do
            dir = abspath(mktempdir())
            try
                setup_longline_repo!(dir)
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                hits = filter(d -> d.rule_id == "protected-paths" && d.path == "schemas/config.schema.json", res.violations)
                @test length(hits) == 1
                @test !isempty(only(hits).diff_preview)
                io = IOContext(IOBuffer(), :color => false)
                for w in (80, 140)
                    human = AgentRuleLint.format_human(res; root = dir, io = io, output_width = w)
                    assert_human_width_cap(human, w)
                    @test !human_output_uses_box_drawing(human)
                    section = protected_paths_section(human)
                    want_after = read(joinpath(LONGLINE_GOLDEN_DIR, "after_w$(w)_gutter.txt"), String)
                    @test section == chomp(want_after)
                    out_pin = AgentRuleLint.format_human(res; root = dir, io = io, output_width = w)
                    out_cols = withenv("COLUMNS" => string(w)) do
                        AgentRuleLint.format_human(res; root = dir, io = io, output_width = w)
                    end
                    @test out_cols == out_pin
                end
            finally
                rm(dir; recursive = true, force = true)
            end
        end
    end
end
