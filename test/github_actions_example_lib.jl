# examples/github-actions/agentrulelint.yml: actionlint when available; pin SHA always.

const _GA_EXAMPLE = joinpath(ROOT, "examples", "github-actions", "agentrulelint.yml")

const _GA_ACTION_USES = r"uses:\s*([^\s#]+)"

function _ga_example_pinned_uses!(path::AbstractString = _GA_EXAMPLE)
    text = read(path, String)
    for m in eachmatch(_GA_ACTION_USES, text)
        ref = strip(String(m.captures[1]))
        occursin(r"@[0-9a-f]{40}$", ref) ||
            error("unpinned action ref in $path: $ref")
    end
    return nothing
end

function _ga_example_ensure_lint_tools!()
    al = Sys.which("actionlint")
    pn = Sys.which("pinact")
    al !== nothing && pn !== nothing && return (String(al), String(pn))
    (Sys.islinux() || Sys.isapple()) || error("actionlint and pinact required on this platform")
    bin = mktempdir()
    env = copy(ENV)
    env["ACTIONS_LINT_GO_SYSTEM"] = "1"
    env["ACTIONS_LINT_BIN"] = bin
    env["GOPATH"] = mktempdir()
    setup = joinpath(ROOT, ".github", "actions-lint-setup.sh")
    cmd = ```bash -c "source '$(setup)' && actions_lint_install_tools"```
    success(run(setenv(cmd, env))) ||
        error("failed to install actionlint/pinact for example workflow test")
    al = joinpath(bin, "actionlint")
    pn = joinpath(bin, "pinact")
    isfile(al) && isfile(pn) || error("actionlint/pinact missing after install")
    return (al, pn)
end

function _ga_example_run_actionlint!(path::AbstractString = _GA_EXAMPLE)
    al, _ = _ga_example_ensure_lint_tools!()
    return success(run(ignorestatus(`$al $path`))) || error("actionlint failed on $path")
end

function _ga_example_run_pinact!(path::AbstractString = _GA_EXAMPLE)
    _, pn = _ga_example_ensure_lint_tools!()
    return success(run(ignorestatus(`$pn run --fix=false --no-api $path`))) ||
        error("pinact failed on $path")
end

function github_actions_example_checks()::Nothing
    text = read(_GA_EXAMPLE, String)
    occursin("fetch-depth: 0", text) || error("example workflow missing fetch-depth: 0")
    occursin("Guardrails (AgentRuleLint.jl)", text) ||
        error("example workflow missing Guardrails job name")
    occursin("needs-approval", text) &&
        error("example workflow must not include a Needs approval job (see docs/ci.md)")
    _ga_example_pinned_uses!()
    _ga_example_run_actionlint!()
    _ga_example_run_pinact!()
    return nothing
end
