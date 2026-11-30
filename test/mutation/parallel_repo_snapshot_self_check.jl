# Stress: parallel git clones of MUTATION_ROOT while workers touch live .git must not ENOENT.

include("mutation_lib.jl")

const _ROUNDS = 12
const _WORKERS = 4

function _one_round()
    parent, repo = _mutation_temp_repo()
    try
        read(`git -C $(MUTATION_ROOT) status --porcelain -- src`, String)
        isfile(joinpath(repo, "Project.toml")) || error("snapshot missing Project.toml")
        return true
    finally
        rm(parent; recursive = true, force = true)
    end
end

errors = Threads.Atomic{Int}(0)
@sync for _ in 1:_WORKERS
    @async begin
        try
            for _ in 1:_ROUNDS
                _one_round()
            end
        catch
            Threads.atomic_add!(errors, 1)
        end
    end
end
errors[] != 0 && exit(3)
println("PASS: parallel repo snapshot self-check")
exit(0)
