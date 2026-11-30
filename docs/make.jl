# Build the documentation site with Documenter.jl.
#
#     julia +1.13 --project=docs -e 'using Pkg; Pkg.instantiate()'
#     julia +1.13 --project=docs docs/make.jl
#
# The pages stay as flat files in docs/ so that tests and source messages that
# name docs/<page>.md keep working. This script copies them into a staging
# directory, adds the generated pages (rules, CLI help), and builds from there.

using Documenter
using AgentRuleLint

const DOCS_DIR = @__DIR__
const REPO_URL = "https://github.com/yamanori99/AgentRuleLint.jl"
const BLOB_URL = REPO_URL * "/blob/main/"

const PAGES = [
    "Home" => "index.md",
    "Getting started" => "getting-started.md",
    "Guide" => [
        "levels-and-suppression.md",
        "ci.md",
    ],
    "For coding agents" => "for-agents.md",
    "Reference" => [
        "rules.md",
        "cli.md",
        "schema-contract.md",
    ],
    "Development" => [
        "test-integrity-classification.md",
        "test-integrity-skip-reasons.md",
        "moved-definition-classification.md",
    ],
]

const GENERATED = ("rules.md", "cli.md")

"""Rewrite links that leave docs/ (`../path`) to the file on GitHub."""
function rewrite_repo_links(text::AbstractString)
    return replace(text, r"\]\(\.\./([^)\s]+)\)" => s -> "](" * BLOB_URL * s[6:(end - 1)] * ")")
end

"""Show a block between `<!-- name -->` and `<!-- /name -->` markers as a code block.

The markers let tests compare the block with the source; Documenter would
print them as text.
"""
function render_marked_blocks(text::AbstractString)
    return replace(text, r"^<!-- /[^>]*-->$"m => "```", r"^<!-- [^/][^>]*-->$"m => "```text")
end

function page_files(pages)
    files = String[]
    for (_, v) in pages
        v isa AbstractString ? push!(files, v) : append!(files, v)
    end
    return files
end

function generated_rules_page()
    io = IOBuffer()
    println(io, "# Rules\n")
    println(io, "This page is generated from the rule definitions. It shows each rule as")
    println(io, "`agentrulelint explain <rule-id>` prints it with no config file.\n")
    for def in sort(AgentRuleLint.RULE_DEFS; by = d -> d.id)
        spec = AgentRuleLint.attach_rule_explain_docs(AgentRuleLint.rule_def_to_spec(def))
        println(io, "## `", def.id, "`\n")
        println(io, "```text")
        println(io, rstrip(AgentRuleLint.format_explain_rule(spec; enabled = true)))
        println(io, "```\n")
    end
    return String(take!(io))
end

function captured_help(cmd::String)
    pipe = Pipe()
    redirect_stdout(pipe) do
        AgentRuleLint._print_cli_help(cmd)
    end
    close(pipe.in)
    return rstrip(read(pipe, String))
end

function generated_cli_page()
    io = IOBuffer()
    println(io, "# Command line\n")
    println(io, "This page is generated from `agentrulelint --help`.\n")
    for (title, cmd) in ("check, init, explain, report" => "check", "ratchet" => "ratchet")
        println(io, "## ", title, "\n")
        println(io, "```text")
        println(io, captured_help(cmd))
        println(io, "```\n")
    end
    return String(take!(io))
end

function stage_sources()
    src = mktempdir()
    for name in page_files(PAGES)
        name in GENERATED && continue
        text = read(joinpath(DOCS_DIR, name), String)
        write(joinpath(src, name), render_marked_blocks(rewrite_repo_links(text)))
    end
    write(joinpath(src, "rules.md"), generated_rules_page())
    write(joinpath(src, "cli.md"), generated_cli_page())
    return src
end

makedocs(;
    sitename = "AgentRuleLint.jl",
    source = stage_sources(),
    build = joinpath(DOCS_DIR, "build"),
    pages = PAGES,
    format = Documenter.HTML(; prettyurls = get(ENV, "CI", "") == "true", edit_link = nothing),
    remotes = nothing,
    checkdocs = :none,
    warnonly = false,
)

deploydocs(; repo = "github.com/yamanori99/AgentRuleLint.jl.git", devbranch = "main", push_preview = false)
