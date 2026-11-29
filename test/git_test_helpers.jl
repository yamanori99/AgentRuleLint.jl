# Test-only git helpers; all test git invocations must go through here.

const _git = AgentRuleLint

"""Initialize a temp repo with local identity (isolated git)."""
function init_git_repo!(dir::AbstractString)
    dir = abspath(String(dir))
    _git.run_git_cmd(dir, "init", "-q", "-b", "main"; cwd = dir)
    _git.run_git_cmd(dir, "config", "user.email", "agentrulelint@test"; cwd = dir)
    _git.run_git_cmd(dir, "config", "user.name", "agentrulelint"; cwd = dir)
    return nothing
end

function git_commit_all!(dir::AbstractString, msg::AbstractString)
    dir = abspath(String(dir))
    _git.run_git_cmd(dir, "add", "-A"; cwd = dir)
    _git.run_git_cmd(dir, "-c", "commit.gpgsign=false", "commit", "-q", "-m", String(msg); cwd = dir)
    return nothing
end

function git_read(repo::AbstractString, args::AbstractString...)
    return String(_git.read_git_cmd(abspath(String(repo)), args...; error_prefix = "test git failed"))
end

function git_repo_status_porcelain(
        repo::AbstractString;
        untracked_all::Bool = false,
        paths::Vector{String} = String[],
    )
    args = String["status", "--porcelain"]
    untracked_all && push!(args, "--untracked-files=all")
    !isempty(paths) && append!(args, vcat("--", paths))
    return git_read(repo, args...)
end

function minimal_project_cfg()
    ver = string(pkgversion(AgentRuleLint))
    return """
    agentrulelint_version = \"=$(ver)\"

    [[project_rules]]
    id = \"diff-literal\"
    level = \"deny\"
    paths = [\"**\"]
    forbid_literals = [\"FORBIDDEN_DIFF_TOKEN\"]
    intent = \"\"
    do_not = \"\"
    """
end

"""Sorted active violation `(rule_id, path)` pairs for git-isolation comparisons."""
function active_violation_paths(res::AgentRuleLint.CheckResult)
    active = AgentRuleLint.active_violations(res.violations)
    tup = Tuple{String, String}[(d.rule_id, d.path) for d in active]
    return sort(tup)
end

"""Repo where hostile `core.excludesfile` changes manifest-sync unless config is isolated."""
function manifest_sync_hostile_fixture!(dir::AbstractString, hostile_home::AbstractString)
    init_git_repo!(dir)
    exclude = joinpath(hostile_home, "exclude")
    write(exclude, "*\n")
    open(joinpath(hostile_home, ".gitconfig"), "w") do io
        println(io, "[core]")
        println(io, "\texcludesfile = $(exclude)")
    end
    write(
        joinpath(dir, ".AgentRuleLint.jl.toml"),
        """
        agentrulelint_version = \"=$(string(pkgversion(AgentRuleLint)))\"

        [rules.manifest-sync]
        level = \"deny\"
        """,
    )
    write(joinpath(dir, "Project.toml"), "name = \"t\"\n")
    write(joinpath(dir, "Manifest.toml"), "manifest_format = \"2.0\"\n\n[deps]\n")
    git_commit_all!(dir, "track project/manifest")
    return nothing
end

function rename_diff_literal_isolation_fixture(dir::AbstractString)
    init_git_repo!(dir)
    write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_project_cfg())
    write(joinpath(dir, "src.jl"), "v=1\n")
    git_commit_all!(dir, "base")
    _git.run_git_cmd(dir, "mv", "src.jl", "dst.jl"; cwd = dir)
    write(joinpath(dir, "dst.jl"), "v=1\nx=\"FORBIDDEN_DIFF_TOKEN\"\n")
    git_commit_all!(dir, "rename and literal")
    return nothing
end
