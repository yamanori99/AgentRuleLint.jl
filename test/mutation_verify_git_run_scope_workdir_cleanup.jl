using AgentRuleLint

scope_workdir = Ref("")
AgentRuleLint.git_run_scope() do
    path = AgentRuleLint._git_global_config_path()
    scope_workdir[] = dirname(path)
end
isdir(scope_workdir[]) || exit(0)
exit(42)
