# Built-in `worktree-symlink`: report worktree symlinks for human review (plain and `--diff`).

const WORKTREE_SYMLINK_RULE = "worktree-symlink"

function _worktree_symlink_spec(policy::PolicyBundle)
    spec = get(policy.rules, WORKTREE_SYMLINK_RULE, nothing)
    spec === nothing &&
        throw(InternalError("built-in rule $WORKTREE_SYMLINK_RULE missing from policy"))
    return spec
end

function _worktree_symlink_status_word(st::Char)
    st == 'A' && return "added"
    st == 'D' && return "deleted"
    st == 'R' && return "renamed"
    st == 'C' && return "copied"
    st == 'T' && return "typechanged"
    return "modified"
end

function _worktree_symlink_span(root::AbstractString, path::AbstractString)
    ap = joinpath(root, path)
    !islink(ap) && return Span(1, 1, 1, 1)
    text = read_worktree_symlink_text(ap)
    return span_from_byte_range(text, 1, min(2, ncodeunits(text)))
end

function _worktree_symlink_plain_message()
    return "tracked symlink (reason: plain check does not follow symlink targets; review or leave for the owner)"
end

function _worktree_symlink_diag(
        root::AbstractString,
        path::String,
        status::Union{Char, Nothing},
        policy::PolicyBundle,
    )
    spec = _worktree_symlink_spec(policy)
    word = status === nothing ? "tracked" : _worktree_symlink_status_word(status)
    span = _worktree_symlink_span(root, path)
    message =
        status === nothing ?
        _worktree_symlink_plain_message() :
        "$word symlink (reason: `--diff` does not follow symlink targets; review or leave for the owner)"
    eff = _effective_rule_level(policy, spec.level)
    return Violation(
        WORKTREE_SYMLINK_RULE,
        Origin.AGENTRULELINT,
        eff,
        path,
        span,
        span.start_line,
        "",
        ExpectStatus.NONE,
        false,
        message,
        spec.intent,
        spec.do_not,
        FindingDisposition.NEEDS_HUMAN_APPROVAL;
        fix = spec.fix,
    )
end

"""
    enforce_diff_worktree_symlinks(root, base, policy)

Diff-scoped: report worktree symlinks among changed paths (never dereference targets).
"""
function enforce_diff_worktree_symlinks(root::AbstractString, base::AbstractString, policy::PolicyBundle)
    _worktree_symlink_spec(policy)
    out = Violation[]
    for ev in git_diff_path_events_with_untracked(root, base)
        ev.status == 'D' && continue
        p = normalize_path(ev.path)
        worktree_path_is_symlink(root, p) || continue
        push!(out, _worktree_symlink_diag(root, p, ev.status, policy))
    end
    return out
end

"""
    enforce_plain_worktree_symlinks(root, policy, paths)

Plain-scoped: report worktree symlinks in the lint file set (never dereference targets).
"""
function enforce_plain_worktree_symlinks(
        root::AbstractString,
        policy::PolicyBundle,
        paths::Vector{String},
        lint_target_set::Set{String},
    )
    _worktree_symlink_spec(policy)
    out = Violation[]
    for p in paths
        p = normalize_path(p)
        worktree_path_is_symlink(root, p) || continue
        worktree_symlink_redundant_in_lint_set(root, p, lint_target_set) && continue
        push!(out, _worktree_symlink_diag(root, p, nothing, policy))
    end
    return out
end

const _WORKTREE_SYMLINK_EXPLAIN_DETAIL = """
Reports worktree symlinks instead of reading symlink targets. Under `--diff <base>`, each
changed, added, or typechanged symlink in the diff is reported. Plain `check` reports every
symlink in the lint file set except when the target is another lint path (the target is
linted on its own).

Symlink targets are not read or linted. Findings use disposition `needs-human-approval`.
Without `--approval-by-review`, they count toward exit like a `deny`-level rule. With
`--approval-by-review`, they are listed in the review section and do not set a non-zero
exit by themselves.
"""

function worktree_symlink_explain_extra()
    return Dict{Symbol, String}(:detail => strip(_WORKTREE_SYMLINK_EXPLAIN_DETAIL))
end

const WORKTREE_SYMLINK_RULE_DEF = RuleDef(
    WORKTREE_SYMLINK_RULE,
    Origin.AGENTRULELINT,
    Level.DENY,
    "Surface worktree symlinks for owner review instead of following symlink targets.",
    "Retarget or add symlinks to slip changes past lint or to read outside the repository.",
    "Revert the symlink change, or leave it for the owner to approve with --approval-by-review.",
    "worktree symlink (not followed)",
    RuleClassification.EXACT,
    Dict{Symbol, String}(),
    "worktree_symlink.jl",
    "test_worktree_symlinks.jl",
    ("test/test_worktree_symlinks.jl",),
)
