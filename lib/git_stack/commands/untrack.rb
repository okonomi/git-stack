# frozen_string_literal: true

module GitStack
  module Commands
    class Untrack < Command
      def run
        branch = Stack::Branch.new(Git::Head.branch)
        tracked = !branch.parent.empty?
        # Either way: a hand-edited config can leave the other settings without a parent.
        branch.untrack!
        info(tracked ? "'#{branch.name}' is no longer tracked in a stack" : "'#{branch.name}' is not in a stack")
        nil
      end
    end
  end
end
