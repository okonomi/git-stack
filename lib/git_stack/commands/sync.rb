# frozen_string_literal: true

def cmd_restack(_args)
  run_stack_rebase(false, "restack", "restacking", false, false)
end

def cmd_sync(args)
  run_stack_rebase(true, "sync", "syncing", has_flag?(args, "--all"), has_flag?(args, "--prune"))
end
