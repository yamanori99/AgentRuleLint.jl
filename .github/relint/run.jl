using JSON
using ReLint: LintContext, LintResult, LintRuleReport, is_fatal, is_recommendation, is_violation, lint_file
import ReLint

const CSTParser = ReLint.CSTParser
const PlainFormat = ReLint.PlainFormat
const print_header = ReLint.print_header
const print_report = ReLint.print_report

const ROOT = abspath(ARGS[1])
const OUTDIR = abspath(ARGS[2])

function collect_files(root::String)
    files = String[]
    for dir in ("src", "test")
        base = joinpath(root, dir)
        isdir(base) || continue
        for (rootpath, dirs, fnames) in walkdir(base)
            if occursin(joinpath("test", "corpus"), rootpath) || endswith(rootpath, "corpus")
                empty!(dirs)
                continue
            end
            for f in fnames
                endswith(f, ".jl") && push!(files, joinpath(rootpath, f))
            end
        end
    end
    return sort!(files)
end

rule_key(r::LintRuleReport) = string(nameof(typeof(r.rule)))

function severity(r::LintRuleReport)
    is_fatal(r) && return "fatal"
    is_violation(r) && return "violation"
    is_recommendation(r) && return "recommendation"
    return "unknown"
end

function count_severities(reports::Vector{LintRuleReport})
    fatal = violation = recommendation = 0
    for r in reports
        if is_fatal(r)
            fatal += 1
        elseif is_violation(r)
            violation += 1
        elseif is_recommendation(r)
            recommendation += 1
        end
    end
    return fatal, violation, recommendation
end

ReLint.MAX_REPORTED_ERRORS = typemax(Int)
files = collect_files(ROOT)
mkpath(OUTDIR)

rev = strip(read(joinpath(@__DIR__, "..", "relint-rev"), String))
isempty(rev) && error("relint-rev pin missing or empty")

context = LintContext()

parse_failures = Tuple{String,String}[]
for f in files
    content = read(f, String)
    ast = CSTParser.parse(content, true)
    if CSTParser.has_error(ast) || ReLint.haserror(ast)
        push!(parse_failures, (relpath(f, ROOT), "CSTParser reported errors"))
    end
end

all_reports = LintRuleReport[]
io_full = open(joinpath(OUTDIR, "relint-full.log"), "w")
formatter = PlainFormat()
t0 = time()
for f in files
    reports = lint_file(f, context)
    append!(all_reports, reports)
    if !isempty(reports)
        scratch = LintResult()
        print_header(formatter, io_full, f)
        for r in reports
            print_report(formatter, io_full, r, scratch)
        end
    end
end
elapsed = time() - t0
close(io_full)

fatal_count, violation_count, recommendation_count = count_severities(all_reports)
finding_count = length(all_reports)

by_rule = Dict{String, Vector{LintRuleReport}}()
for r in all_reports
    push!(get!(by_rule, rule_key(r), LintRuleReport[]), r)
end

findings = Vector{Dict{String,Any}}()
for r in all_reports
    push!(findings, Dict(
        "rule" => rule_key(r),
        "severity" => severity(r),
        "path" => relpath(r.file, ROOT),
        "line" => r.line,
        "column" => r.column,
        "message" => r.msg,
        "disabled" => r.is_disabled,
    ))
end

summary = Dict{String,Any}(
    "relint_rev" => rev,
    "files_scanned" => length(files),
    "finding_count" => finding_count,
    "fatal_count" => fatal_count,
    "violation_count" => violation_count,
    "recommendation_count" => recommendation_count,
    "parse_failure_count" => length(parse_failures),
    "parse_failures" => [Dict("path" => p, "note" => n) for (p, n) in parse_failures],
    "elapsed_seconds" => round(elapsed; digits=3),
    "machine_readable_note" => "ReLint.generate_report can write a single CloudEvents-style JSON object with the markdown report embedded (not per-finding JSON). SARIF is not provided. This job writes relint-findings.jsonl (one JSON object per line) using JSON.jl.",
    "by_rule" => Dict(
        k => Dict(
            "count" => length(v),
            "severity" => isempty(v) ? "" : severity(first(v)),
            "sample" => ["$(relpath(r.file, ROOT)):$(r.line)" for r in v[1:min(3, end)]],
        ) for (k, v) in by_rule
    ),
)

# Avoid double-scanning for files_with_findings — compute from reports
files_with_findings = Set(relpath(r.file, ROOT) for r in all_reports)
summary["files_with_findings"] = length(files_with_findings)

open(joinpath(OUTDIR, "relint-summary.json"), "w") do io
    JSON.print(io, summary, 2)
end
open(joinpath(OUTDIR, "relint-findings.jsonl"), "w") do io
    for row in findings
        println(io, JSON.json(row))
    end
end

summary_path = get(ENV, "GITHUB_STEP_SUMMARY", joinpath(OUTDIR, "step-summary.md"))
open(summary_path, "a") do io
    println(io, "## Conventions (ReLint.jl)\n")
    println(io, "- Pin: `RelationalAI-oss/ReLint.jl` @ `$(rev)`")
    println(io, "- Scope: `src/`, `test/` (excluding `test/corpus/`)")
    println(io, "- Files scanned: $(length(files))")
    println(io, "- Wall time: $(round(elapsed; digits=1)) s")
    println(io, "- Parse failures (CSTParser): $(length(parse_failures))")
    println(
        io,
        "- Findings: $(finding_count) ",
        "($(fatal_count) fatal, ",
        "$(violation_count) violation, ",
        "$(recommendation_count) recommendation)\n",
    )
    if !isempty(parse_failures)
        println(io, "### Parse failures\n")
        for (p, n) in parse_failures[1:min(10, end)]
            println(io, "- `$(p)`: $(n)")
        end
        if length(parse_failures) > 10
            println(io, "- … and $(length(parse_failures) - 10) more (see artifact)")
        end
        println(io)
    end
    if isempty(by_rule)
        println(io, "No findings.\n")
    else
        println(io, "### Findings by rule\n")
        println(io, "| Rule (Julia type) | Count | Sample locations |")
        println(io, "|---|---:|---|")
        for k in sort(collect(keys(by_rule)); by = x -> -length(by_rule[x]))
            v = by_rule[k]
            br = summary["by_rule"][k]
            sample = join(["`$(s)`" for s in br["sample"]], ", ")
            println(io, "| `$(k)` | $(length(v)) | $(sample) |")
        end
        println(io)
    end
    println(
        io,
        "Artifact `relint-report`: `relint-full.log`, `relint-summary.json`, ",
        "`relint-findings.jsonl`. Upstream ReLint has no SARIF; ",
        "optional `json_filename` output is a CloudEvents wrapper around the markdown report.\n",
    )
end

exit(finding_count > 0 ? 1 : 0)