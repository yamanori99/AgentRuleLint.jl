# Hermetic long-line protected-paths gutter (#196-style); goldens pinned under test/goldens/human_snippet_longline/.
# Before gutters pinned from origin/main at 66cb2eb; after gutters from this branch formatter.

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

function protected_paths_gutter_lines(human::AbstractString)
    lines = split(human, '\n'; keepempty = true)
    out = String[]
    grab = false
    cp = AgentRuleLint.HUMAN_CODE_PREFIX
    up = AgentRuleLint.HUMAN_UNDERLINE_PREFIX
    for line in lines
        if occursin("protected-paths", line) && startswith(strip(line), "┌")
            grab = true
            continue
        end
        grab || continue
        startswith(strip(line), "└") && break
        s = AgentRuleLint.strip_ansi(line)
        if startswith(s, cp)
            push!(out, s)
        elseif startswith(s, up) && (occursin('^', s) || occursin('_', s))
            push!(out, s)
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
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                hits = filter(d -> d.rule_id == "protected-paths" && d.path == "schemas/config.schema.json", res.violations)
                @test length(hits) == 1
                io = IOContext(IOBuffer(), :color => false)
                for w in (80, 140)
                    human = AgentRuleLint.format_human(res; root = dir, io = io, output_width = w)
                    assert_human_width_cap(human, w)
                    gutter = protected_paths_gutter_lines(human)
                    want_after = read(joinpath(LONGLINE_GOLDEN_DIR, "after_w$(w)_gutter.txt"), String)
                    @test gutter == chomp(want_after)
                    out_pin = AgentRuleLint.format_human(res; root = dir, io = io, output_width = w)
                    out_cols = withenv("COLUMNS" => string(w)) do
                        AgentRuleLint.format_human(res; root = dir, io = io, output_width = w)
                    end
                    @test out_cols == out_pin
                    prefix = AgentRuleLint.HUMAN_CODE_PREFIX
                    code_line = only(filter(l -> startswith(l, prefix), split(gutter, '\n'; keepempty = true)))
                    body = strip(code_line[(length(prefix) + 1):end])
                    budget = AgentRuleLint.human_codeblock_body_budget(w)
                    @test textwidth(body) <= budget
                    @test !occursin("(+", body)
                    @test !occursin("chars omitted)", body)
                    @test !occursin('~', gutter)
                end
            finally
                rm(dir; recursive = true, force = true)
            end
        end
    end

    @testset "codeblock budget is output width minus gutter prefix" begin
        w = 80
        b = AgentRuleLint.human_codeblock_body_budget(w)
        @test b == w - AgentRuleLint.visible_textwidth(AgentRuleLint.HUMAN_CODE_PREFIX)
        @test textwidth(AgentRuleLint.HUMAN_CODE_PREFIX) == 8
        @test b == 72
    end
end
