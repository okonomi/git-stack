# frozen_string_literal: true

module GitStack
  def self.cmd_restack(_args)
    run_stack_rebase(false, "restack", "restacking", false, false)
  end

  def self.cmd_sync(args)
    run_stack_rebase(true, "sync", "syncing", has_flag?(args, "--all"), has_flag?(args, "--prune"))
  end
end
