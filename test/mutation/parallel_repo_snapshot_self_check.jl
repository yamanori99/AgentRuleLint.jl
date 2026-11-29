# Regression guard for #220: parallel materialize must not race live `.git/` while
# other harness workers call `git -C MUTATION_ROOT status` (cp → copyfile ENOENT on 1.14-pre).

include("mutation_lib.jl")

const _SELF_ROOT = MUTATION_ROOT

function _parallel_materialize_git_stress_once()
    errs = Channel{String}(0)
    @sync begin
        for _ in 1:4
            @async begin
                parent, tmp = _mutation_temp_repo()
                try
                    isfile(joinpath(tmp, "Project.toml")) ||
                        push!(errs, "snapshot missing Project.toml")
                finally
                    rm(parent; recursive = true, force = true)
                end
            end
        end
        for _ in 1:8
            @async read(`git -C $_SELF_ROOT status --porcelain -- src`, String)
        end
    end
    close(errs)
    for msg in errs
        error(msg)
    end
    return nothing
end

for _ in 1:25
    _parallel_materialize_git_stress_once()
end
println("PASS: parallel repo snapshot self check")
