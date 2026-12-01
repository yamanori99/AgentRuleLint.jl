# Manual race probe: parallel `cp(MUTATION_ROOT, …)` while git touches `.git/`.
# Not part of mutation `run_all` (lives under detectors/). Expect intermittent copyfile ENOENT on cp.

include(joinpath(@__DIR__, "..", "mutation_lib.jl"))

const _ROUNDS = 50
const _WORKERS = 8

function _one_round_cp()
    parent = mktempdir()
    try
        cp(MUTATION_ROOT, parent; force = true)
        _mutation_snapshot_git_status!(MUTATION_ROOT)
        isfile(joinpath(parent, "Project.toml")) || error("snapshot missing Project.toml")
        return true
    finally
        rm(parent; recursive = true, force = true)
    end
end

errors = Threads.Atomic{Int}(0)
copyfile_hits = Threads.Atomic{Int}(0)
@sync for _ in 1:_WORKERS
    @async begin
        try
            for _ in 1:_ROUNDS
                _one_round_cp()
            end
        catch err
            if err isa Base.IOError
                Threads.atomic_add!(errors, 1)
                occursin("copyfile", sprint(showerror, err)) &&
                    Threads.atomic_add!(copyfile_hits, 1)
            elseif err isa Base.SystemError
                Threads.atomic_add!(errors, 1)
            else
                rethrow(err)
            end
        end
    end
end
println("parallel_cp_probe: workers=$_WORKERS rounds=$_WORKERS×$_ROUNDS errors=$(errors[]) copyfile=$(copyfile_hits[])")
errors[] != 0 ? exit(3) : exit(0)
