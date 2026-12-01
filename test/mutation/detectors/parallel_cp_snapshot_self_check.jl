# Same shape as parallel_repo_snapshot_self_check.jl but uses cp (legacy snapshot).
# Manual comparison only (under detectors/; not run from run_all).

include(joinpath(@__DIR__, "..", "mutation_lib.jl"))

const _ROUNDS = 12
const _WORKERS = 4

function _one_round_cp()
    assert_mutation_snapshot_worktree_clean!("parallel cp snapshot self-check")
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
                _one_round_cp()
            end
        catch err
            _stress_round_failed!(err)
        end
    end
end
errors[] != 0 && exit(3)
println("PASS: parallel cp snapshot self-check")
exit(0)
