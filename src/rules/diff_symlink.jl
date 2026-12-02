# Built-in `diff-symlink`: `--diff` reports changed worktree symlinks for human review.

const DIFF_SYMLINK_RULE = "diff-symlink"

function _diff_symlink_spec(policy::PolicyBundle)
    spec = get(policy.rules, DIFF_SYMLINK_RULE, nothing)
    spec === nothing &&
        throw(InternalError("built-in rule $DIFF_SYMLINK_RULE missing from policy"))
    return spec
end

function _diff_symlink_status_word(st::Char)
    st == 'A' && return "added"
    st == 'D' && return "deleted"
    st == 'R' && return "renamed"
    st == 'C' && return "copied"
    st == 'T' && return "typechanged"
    return "modified"
end

function _diff_symlink_span(root::AbstractString, path::AbstractString)
    ap = joinpath(root, path)
    !islink(ap) && return Span(1, 1, 1, 1)
    text = read_worktree_symlink_text(ap)
    return span_from_byte_range(text, 1, min(2, ncodeunits(text)))
end

function _diff_symlink_diag(
        root::AbstractString,
        path::String,
        status::Char,
        policy::PolicyBundle,
    )
    spec = _diff_symlink_spec(policy)
    word = _diff_symlink_status_word(status)
    span = _diff_symlink_span(root, path)
    message = "$word symlink (reason: `--diff` does not follow symlink targets; review or leave for the owner)"
    eff = _effective_rule_level(policy, spec.level)
    return Violation(
        DIFF_SYMLINK_RULE,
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
    enforce_diff_symlinks(root, base, policy)

Diff-scoped: report worktree symlinks among changed paths (never dereference targets).
"""
function enforce_diff_symlinks(root::AbstractString, base::AbstractString, policy::PolicyBundle)
    _diff_symlink_spec(policy)
    out = Violation[]
    for ev in git_diff_path_events_with_untracked(root, base)
        ev.status == 'D' && continue
        p = normalize_path(ev.path)
        worktree_path_is_symlink(root, p) || continue
        push!(out, _diff_symlink_diag(root, p, ev.status, policy))
    end
    return out
end

const _DIFF_SYMLINK_EXPLAIN_DETAIL = """
Runs only with `--diff <base>`. Reports each changed, added, or typechanged worktree
symlink in the diff. Symlink targets are not read or linted.

Findings use disposition `needs-human-approval`. Without `--approval-by-review`, they
count toward exit like a `deny`-level rule. With `--approval-by-review`, they are listed
in the review section and do not set a non-zero exit by themselves.

Plain `check` without `--diff` is unchanged (symlinks may still be followed elsewhere).
"""

function diff_symlink_explain_extra()
    return Dict{Symbol, String}(:detail => strip(_DIFF_SYMLINK_EXPLAIN_DETAIL))
end

const DIFF_SYMLINK_RULE_DEF = RuleDef(
    DIFF_SYMLINK_RULE,
    Origin.AGENTRULELINT,
    Level.DENY,
    "Surface changed symlinks in --diff for owner review instead of following targets.",
    "Retarget or add symlinks to slip changes past diff-scoped lint.",
    "Revert the symlink change, or leave it for the owner to approve with --approval-by-review.",
    "changed symlink in --diff",
    RuleClassification.EXACT,
    Dict{Symbol, String}(),
    "diff_symlink.jl",
    "test_diff_symlinks.jl",
    ("test/test_diff_symlinks.jl",),
)
