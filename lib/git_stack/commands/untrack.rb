# frozen_string_literal: true

module GitStack
  module Commands
    class Untrack < Command
      def run
        branch = Git::Head.branch
        tracked = !Stack::Config.parent_of(branch).empty?
        # Either way: a hand-edited config can leave the other settings without a parent.
        Stack::Config.untrack!(branch)
        info(tracked ? "'#{branch}' is no longer tracked in a stack" : "'#{branch}' is not in a stack")
        nil
      end
    end
  end
end
