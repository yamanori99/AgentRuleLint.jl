# Stress: parallel git clones of MUTATION_ROOT while workers touch live .git must not ENOENT.

include("mutation_lib.jl")

const _ROUNDS = 12
const _WORKERS = 4

function _one_round()
    assert_mutation_snapshot_worktree_clean!("parallel repo snapshot self-check")
    parent, repo = _mutation_temp_repo()
    try
        _mutation_snapshot_git_status!(MUTATION_ROOT)
        isfile(joinpath(repo, "Project.toml")) || error("snapshot missing Project.toml")
        return true
    finally
        rm(parent; recursive = true, force = true)
    end
end

function _stress_round_failed!(err)
    err isa Base.IOError || err isa Base.SystemError || rethrow(err)
    Threads.atomic_add!(errors, 1)
    return nothing
end

errors = Threads.Atomic{Int}(0)
@sync for _ in 1:_WORKERS
    @async begin
        try
            for _ in 1:_ROUNDS
                _one_round()
            end
        catch err
            _stress_round_failed!(err)
        end
    end
end
errors[] != 0 && exit(3)
println("PASS: parallel repo snapshot self-check")
exit(0)
