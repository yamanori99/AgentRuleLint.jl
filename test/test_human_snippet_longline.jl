# Hermetic long-line protected-paths gutter (#196-style); goldens pinned under test/goldens/human_snippet_longline/.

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
    padding = "x" ^ 820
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

function longline_check_result(dir::AbstractString)
    return AgentRuleLint.check(dir; diff_base = "HEAD^1")
end

function protected_paths_gutter_lines(human::AbstractString)
    lines = split(human, '\n'; keepempty = true)
    out = String[]
    in_hit = false
    for line in lines
        if occursin("protected-paths", line) && startswith(strip(line), "┌")
            in_hit = true
            empty!(out)
        end
        in_hit || continue
        if startswith(AgentRuleLint.strip_ansi(line), AgentRuleLint.HUMAN_CODE_PREFIX)
            push!(out, AgentRuleLint.strip_ansi(line))
        elseif startswith(AgentRuleLint.strip_ansi(line), AgentRuleLint.HUMAN_UNDERLINE_PREFIX)
            push!(out, AgentRuleLint.strip_ansi(line))
        elseif startswith(strip(line), "└")
            break
        end
    end
    return join(out, '\n')
end

function assert_human_width_cap(text::AbstractString, cap::Int)
    for line in split(text, '\n'; keepempty = false)
        startswith(line, "Summary:") && continue
        startswith(AgentRuleLint.strip_ansi(line), "AgentRuleLint v") && continue
        @test textwidth(AgentRuleLint.strip_ansi(line)) <= cap
    end
    return nothing
end

@testset "human snippet longline protected-paths" begin
    @testset "hermetic repo gutter goldens" begin
        AgentRuleLint.git_run_scope() do
            dir = abspath(mktempdir())
            try
                setup_longline_repo!(dir)
                res = longline_check_result(dir)
                hits = filter(d -> d.rule_id == "protected-paths" && d.path == "schemas/config.schema.json", res.violations)
                @test length(hits) == 1
                io = IOContext(IOBuffer(), :color => false)
                for w in (80, 140)
                    human = AgentRuleLint.format_human(res; root = dir, io = io, output_width = w)
                    assert_human_width_cap(human, w)
                    gutter = protected_paths_gutter_lines(human)
                    want_path = joinpath(LONGLINE_GOLDEN_DIR, "after_w$(w)_gutter.txt")
                    @test gutter == read(want_path, String)
                    prefix = AgentRuleLint.HUMAN_CODE_PREFIX
                    code_lines = filter(l -> startswith(l, prefix), split(human, '\n'; keepempty = false))
                    @test length(code_lines) == 1
                    body = strip(code_lines[1][(length(prefix) + 1):end])
                    budget = AgentRuleLint.human_codeblock_body_budget(w)
                    @test textwidth(body) <= budget
                    @test !occursin("(+", body)
                    @test !occursin("chars omitted)", body)
                end
            finally
                rm(dir; recursive = true, force = true)
            end
        end
    end

    @testset "codeblock budget matches prefix and width" begin
        w = 80
        b = AgentRuleLint.human_codeblock_body_budget(w)
        @test b == w - AgentRuleLint.visible_textwidth(AgentRuleLint.HUMAN_CODE_PREFIX)
        @test b == w - 8
    end
end