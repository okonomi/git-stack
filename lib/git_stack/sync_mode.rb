# frozen_string_literal: true

module GitStack
  # The command run as `gh`: GIT_STACK_GH when set, for the tests' stand-in.
  def self.gh_command
    gh = ENV["GIT_STACK_GH"]
    gh.nil? || gh.empty? ? "gh" : gh
  end

  def self.gh_available?
    system("#{Git.sh(gh_command)} --version >/dev/null 2>&1")
    $? == 0
  end

  # Dies if stacking a new branch on `parent` would fork a github stack. GitHub's
  # stacks are linear, and a fork could not be mirrored there. `moving` is the
  # branch being placed, which may already sit on `parent`.
  def self.refuse_github_fork!(topology, parent, moving)
    return nil unless topology.tracked?(parent)

    others = topology.children_of(parent).reject { |child| child == moving }
    return nil if others.empty?
    return nil unless StackConfig.sync_mode_of(parent) == "github"

    Output.die("'#{parent}' is in a github stack and already has '#{others[0]}' on it; a github stack must stay linear")
    nil
  end
end
