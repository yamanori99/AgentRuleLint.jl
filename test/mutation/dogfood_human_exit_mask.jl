include("mutation_lib.jl")

const _DOGFOOD_REL = "scripts/dogfood.sh"
const _PROBE_REL = "test/mutation/detectors/dogfood_human_exit_probe.jl"

const _NEEDLE = raw"""if [[ "${human_exit}" -ne 0 ]]; then
  process_exit="${human_exit}"
"""

const _REPLACEMENT = raw"""if [[ "${human_exit}" -ne 0 ]]; then
  process_exit=0
"""

function _verify_dogfood_human_exit(root::AbstractString)
    cmd = _julia_project_cmd(root, _PROBE_REL)
    return mutation_verify_detected(cmd; dir = root)
end

function _assert_real_dogfood_clean()
    status = read(`git -C $(MUTATION_ROOT) status --porcelain -- scripts/dogfood.sh`, String)
    isempty(strip(status)) || error("real scripts/dogfood.sh is dirty after mutation harness:\n$status")
    return nothing
end

function run_dogfood_script_mutation(;
        name::String,
        needle::AbstractString,
        replacement::AbstractString,
        verify::Function,
)
    try
        real_path = joinpath(MUTATION_ROOT, _DOGFOOD_REL)
        isfile(real_path) || error("$name: missing $_DOGFOOD_REL")
        orig = read(real_path, String)
        occursin(needle, orig) || error("$name: mutation needle missing in $_DOGFOOD_REL")
        patched = replace(orig, needle => replacement; count = 1)
        patched == orig && error("$name: replacement left script unchanged")

        tmp = mktempdir()
        try
            cp(MUTATION_ROOT, tmp; force = true)
            path = joinpath(tmp, _DOGFOOD_REL)
            isfile(path) || error("$name: missing script in temp copy")
            real_status = read(`git -C $(MUTATION_ROOT) status --porcelain -- scripts/dogfood.sh`, String)
            isempty(strip(real_status)) ||
                error("$name: real scripts/dogfood.sh dirty while mutating temp copy:\n$real_status")
            if verify(tmp)
                error("$name: verify is vacuous (reports mutation detected on unmutated copy)")
            end
            println("  control: not detected")
            cp(MUTATION_ROOT, tmp; force = true)
            path = joinpath(tmp, _DOGFOOD_REL)
            write(path, patched)
            cmp_proc = run(ignorestatus(`cmp -s $real_path $path`))
            _require_no_signal(cmp_proc, "$name: cmp")
            cmp_proc.exitcode == 0 && error("$name: cmp shows temp copy unchanged after mutation")
            if !verify(tmp)
                throw(MutationSurvived("$name: fail-closed check still passed after mutation"))
            end
            println("  mutated: detected")
            println("PASS: ", name)
        finally
            rm(tmp; recursive = true, force = true)
        end
        _assert_real_dogfood_clean()
        return nothing
    catch err
        if err isa MutationSurvived
            println(stderr, err.msg)
            exit(1)
        elseif err isa MutationVerifyCrashed
            showerror(stderr, err)
            println(stderr)
            exit(3)
        end
        showerror(stderr, err)
        println(stderr)
        exit(3)
    end
end

run_dogfood_script_mutation(;
    name = "dogfood masks human linter exit 1",
    needle = _NEEDLE,
    replacement = _REPLACEMENT,
    verify = _verify_dogfood_human_exit,
)