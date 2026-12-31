# frozen_string_literal: true

module GitStack
  module Commands
    # Stop tracking the current branch.
    class Untrack < Command
      def run
        branch = Git::Head.branch
        StackConfig.untrack!(branch)
        info "'#{branch}' is no longer tracked in a stack"
        nil
      end
    end
  end
end
