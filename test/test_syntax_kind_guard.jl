@testset "syntax kind guard (Part A)" begin
    REPO = abspath(@__DIR__, "..")
    SRC = joinpath(REPO, "src")
    RULES = joinpath(SRC, "rules")

    function walk_jl_files(root::AbstractString)
        out = String[]
        for (dir, _, files) in walkdir(root)
            for f in files
                endswith(f, ".jl") || continue
                push!(out, joinpath(dir, f))
            end
        end
        return sort!(out)
    end

    function line_is_summary_comparison(line::AbstractString)
        occursin(r"summary\s*\(", line) || return false
        return occursin(r"==|!=|\sin\s+", line)
    end

    @testset "rules do not import JuliaSyntax" begin
        for path in walk_jl_files(RULES)
            for (i, line) in enumerate(eachline(path))
                occursin(r"\busing\s+JuliaSyntax\b", line) && error("JuliaSyntax import forbidden: $path:$i: $line")
                occursin(r"\bimport\s+JuliaSyntax\b", line) && error("JuliaSyntax import forbidden: $path:$i: $line")
            end
        end
    end

    @testset "src does not compare summary() output" begin
        for path in walk_jl_files(SRC)
            path == joinpath(SRC, "format", "report.jl") && continue
            path == joinpath(SRC, "syntax", "adapter_core.jl") && continue
            for (i, line) in enumerate(eachline(path))
                line_is_summary_comparison(line) && error("summary comparison forbidden: $path:$i: $line")
            end
        end
    end

    # Fingerprinting only: `string(syntax_kind(node))` in definition_compare.jl (not kind policy).
    _kind_stringify_allowlist = Set([joinpath(SRC, "syntax", "definition_compare.jl")])
    _string_kind_call = Regex(raw"string\s*\(\s*(?:syntax_kind|kind)\s*\(", "s")
    _string_kind_alias_compare =
        Regex(raw"string\s*\(\s*[a-zA-Z_][a-zA-Z0-9_]*\s*\)\s*(?:==|!=|\bin\b)", "s")

    function _kind_stringify_violation(path::AbstractString, text::AbstractString)
        path in _kind_stringify_allowlist && return nothing
        if occursin(_string_kind_call, text)
            return "direct string(kind) / string(syntax_kind)"
        end
        # Earlier binding: `sk = string(kind(node))` then `string(sk) == ...`
        if occursin(r"=\s*string\s*\(\s*(?:syntax_kind|kind)\s*\(", text) &&
                occursin(_string_kind_alias_compare, text)
            return "string(kind) alias compared as string"
        end
        return nothing
    end

    @testset "src does not compare kind() via string()" begin
        for path in walk_jl_files(SRC)
            text = read(path, String)
            msg = _kind_stringify_violation(path, text)
            msg === nothing || error("$msg forbidden: $path")
        end
    end
end
