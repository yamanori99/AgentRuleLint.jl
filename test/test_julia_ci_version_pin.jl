@testset "julia-ci-version workflow pin" begin
    _PIN_PATH = joinpath(ROOT, ".github", "julia-ci-version")
    _WORKFLOWS = joinpath(ROOT, ".github", "workflows")

    function _read_ci_baseline()
        text = strip(read(_PIN_PATH, String))
        @test !isempty(text)
        m = match(r"^([0-9]+)\.([0-9]+)$", text)
        m === nothing && error("invalid julia-ci-version (want MAJOR.MINOR): $(repr(text))")
        return text
    end

    function _setup_julia_version_literals(yaml_text::AbstractString)
        lines = split(yaml_text, '\n')
        vals = String[]
        i = 1
        while i <= length(lines)
            if occursin("julia-actions/setup-julia", lines[i])
                j = i + 1
                while j <= length(lines)
                    lj = lines[j]
                    st = strip(lj)
                    if startswith(st, "version:")
                        val = strip(st[(length("version:") + 1):end])
                        if startswith(val, '"') && endswith(val, '"')
                            val = val[2:(end - 1)]
                        elseif startswith(val, '\'') && endswith(val, '\'')
                            val = val[2:(end - 1)]
                        end
                        push!(vals, val)
                        break
                    end
                    if occursin(r"^\s+- uses:", lj) && j > i + 1
                        break
                    end
                    j += 1
                end
            end
            i += 1
        end
        return vals
    end

    @testset "pin file is MAJOR.MINOR" begin
        _read_ci_baseline()
    end

    @testset "setup-julia literals match pin or are exempt" begin
        baseline = _read_ci_baseline()
        for fname in readdir(_WORKFLOWS)
            endswith(fname, ".yml") || continue
            path = joinpath(_WORKFLOWS, fname)
            yaml = read(path, String)
            for val in _setup_julia_version_literals(yaml)
                if startswith(val, "~1.14")
                    continue
                end
                if startswith(val, "\${{")
                    continue
                end
                @test val == baseline || error(
                    "$(relpath(path, ROOT)): setup-julia version $(repr(val)) " *
                        "!= CI baseline $(repr(baseline)) (update .github/julia-ci-version or the workflow)",
                )
            end
        end
    end
end
