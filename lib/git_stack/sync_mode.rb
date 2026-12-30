# frozen_string_literal: true

module GitStack
  # --- sync-mode --------------------------------------------------------------

  # A stack's sync-mode says whether git-stack also keeps it in step with a
  # GitHub stack of pull requests (`github`) or leaves the remote to the user
  # (`local`, the default). Recorded on every branch of the stack, as `stackAnchor`
  # is, so deleting a merged root does not drop the rest back to local.
  SYNC_MODES = ["local", "github"].freeze

  # `branch`'s mode: its own `stackSync`, else `stack.defaultSync`, else local. A
  # value that is neither dies rather than reading as local, which would quietly
  # stop syncing a stack meant for GitHub.
  def self.sync_mode_of(branch)
    key = "branch.#{branch}.stackSync"
    value = git_out("config --get #{sh(key)}")
    if value.empty?
      key = "stack.defaultSync"
      value = git_out("config --get stack.defaultSync")
    end
    return "local" if value.empty?

    die("#{key} must be local or github, not '#{value}'") unless SYNC_MODES.include?(value)
    value
  end

  def self.set_sync_mode(branch, mode)
    git_config_write("branch.#{sh(branch)}.stackSync #{sh(mode)}")
  end

  # The command run as `gh`: GIT_STACK_GH when set, for the tests' stand-in.
  def self.gh_command
    gh = ENV["GIT_STACK_GH"]
    gh.nil? || gh.empty? ? "gh" : gh
  end

  def self.gh_available?
    system("#{sh(gh_command)} --version >/dev/null 2>&1")
    $? == 0
  end

  # Dies if stacking a new branch on `parent` would fork a github stack. GitHub's
  # stacks are linear, and a fork could not be mirrored there. `moving` is the
  # branch being placed, which may already sit on `parent`.
  def self.refuse_github_fork!(topology, parent, moving)
    return nil unless topology.tracked?(parent)

    others = topology.children_of(parent).reject { |child| child == moving }
    return nil if others.empty?
    return nil unless sync_mode_of(parent) == "github"

    die("'#{parent}' is in a github stack and already has '#{others[0]}' on it; a github stack must stay linear")
    nil
  end
end
