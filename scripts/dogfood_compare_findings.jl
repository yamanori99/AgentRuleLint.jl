#!/usr/bin/env julia
# Compare two dogfood.jsonl runs (stdout). Fail closed on bad input.
#
#   julia --startup-file=no --project=<repo> scripts/dogfood_compare_findings.jl BASE_JSONL HEAD_JSONL
#
# Optional env: GITHUB_STEP_SUMMARY (append markdown when set).

using JSON

const SCRIPT = basename(@__FILE__)

function die(msg::AbstractString, code::Int = 1)
    println(stderr, "dogfood_compare: ", msg)
    return exit(code)
end

function load_jsonl(path::AbstractString)::Vector{Dict{String, Any}}
    path = String(path)
    isfile(path) || die("cannot read $(path): file not found")
    recs = Dict{String, Any}[]
    open(path, "r") do io
        for (i, line) in enumerate(eachline(io))
            isempty(strip(line)) && continue
            try
                push!(recs, JSON.parse(line))
            catch err
                err isa InterruptException && rethrow()
                err isa JSON.Error || rethrow()
                throw(ArgumentError("$path: line $i: invalid JSON: $(sprint(showerror, err))"))
            end
        end
    end
    isempty(recs) && die("$(path): empty")
    get(recs[1], "type", nothing) == "header" || die("$(path): first record is not a header")
    get(recs[end], "type", nothing) == "summary" || die("$(path): last record is not a summary")
    return recs
end

function active(recs::Vector{Dict{String, Any}})::Vector{Dict{String, Any}}
    out = Dict{String, Any}[]
    for r in recs[2:(end - 1)]
        get(r, "type", nothing) == "diagnostic" || continue
        get(r, "suppressed", missing) === false || continue
        push!(out, r)
    end
    return out
end

function finding_key(r::Dict{String, Any})
    fp = get(r, "fingerprint", nothing)
    fp === nothing && (fp = get(r, "anchor_line", nothing))
    return (
        get(r, "rule_id", nothing),
        get(r, "path", nothing),
        fp,
        get(r, "disposition", nothing),
    )
end

function finding_line(r::Dict{String, Any})::String
    msg = get(r, "message", "")
    msg = msg isa String ? msg : string(msg)
    first_line = isempty(msg) ? "" : first(split(msg, '\n'; limit = 2))
    path = get(r, "path", "")
    line = get(r, "anchor_line", "")
    rule = get(r, "rule_id", "")
    return strip("$(path):$(line) $(rule) $(first_line)")
end

function append_step_summary(;
        base_exit,
        head_exit,
        only_base::Vector{Dict{String, Any}},
        only_head::Vector{Dict{String, Any}},
        same_sets::Bool,
    )
    summary_path = get(ENV, "GITHUB_STEP_SUMMARY", "")
    isempty(summary_path) && return
    open(summary_path, "a") do io
        println(io, "## Preview (dogfood head linter)\n")
        println(
            io,
            "This job is not the merge gate. Base linter failures or must-fix on the ",
            "head linter do not fail this job.\n",
        )
        println(io, "- Base linter dogfood exit (human): `$(base_exit)`")
        println(io, "- Head linter dogfood exit (human): `$(head_exit)`\n")
        if same_sets
            println(io, "Active finding sets match between base and head linters.")
            return
        end
        println(
            io,
            "Active finding sets differ (expected when a PR changes rules, ",
            "levels, or config):\n",
        )
        if isempty(only_base)
            println(io, "### Only in base linter\n\nNone.\n")
        else
            println(io, "### Only in base linter ($(length(only_base)))\n")
            for r in only_base
                println(io, "- `$(finding_line(r))`")
            end
            println(io)
        end
        if isempty(only_head)
            println(io, "### Only in head linter\n\nNone.\n")
        else
            println(io, "### Only in head linter ($(length(only_head)))\n")
            for r in only_head
                println(io, "- `$(finding_line(r))`")
            end
            println(io)
        end
    end
    return nothing
end

function main(base_path::AbstractString, head_path::AbstractString)
    base_recs = load_jsonl(base_path)
    head_recs = load_jsonl(head_path)
    base_active = active(base_recs)
    head_active = active(head_recs)
    a = Dict(finding_key(r) => r for r in base_active)
    b = Dict(finding_key(r) => r for r in head_active)
    only_base = Dict{String, Any}[a[k] for k in keys(a) if !haskey(b, k)]
    only_head = Dict{String, Any}[b[k] for k in keys(b) if !haskey(a, k)]
    same_sets = isempty(only_base) &&
        isempty(only_head) &&
        length(base_active) == length(head_active)
    base_exit = get(base_recs[end], "exit_code", nothing)
    head_exit = get(head_recs[end], "exit_code", nothing)
    append_step_summary(;
        base_exit,
        head_exit,
        only_base,
        only_head,
        same_sets,
    )
    if same_sets
        println(
            "dogfood_compare: base and head linter active finding sets match ",
            "($(length(base_active)) finding(s))",
        )
        return
    end
    println(
        "dogfood_compare: base and head linter active finding sets differ ",
        "(base=$(length(base_active)), head=$(length(head_active)))",
    )
    println("dogfood_compare: --- base linter findings ($(length(base_active))) ---")
    for r in base_active
        println("dogfood_compare: base: $(finding_line(r))")
    end
    println("dogfood_compare: --- head linter findings ($(length(head_active))) ---")
    for r in head_active
        println("dogfood_compare: head: $(finding_line(r))")
    end
    if !isempty(only_base)
        println("dogfood_compare: --- only in base linter ($(length(only_base))) ---")
        for r in only_base
            println("dogfood_compare: only-base: $(finding_line(r))")
        end
    end
    if !isempty(only_head)
        println("dogfood_compare: --- only in head linter ($(length(only_head))) ---")
        for r in only_head
            println("dogfood_compare: only-head: $(finding_line(r))")
        end
    end
    return nothing
end

if abspath(PROGRAM_FILE) == @__FILE__
    try
        length(ARGS) == 2 || die("usage: $(SCRIPT) BASE_JSONL HEAD_JSONL", 2)
        main(ARGS[1], ARGS[2])
    catch err
        err isa InterruptException && rethrow()
        err isa ArgumentError || rethrow()
        die(string(err))
    end
end
