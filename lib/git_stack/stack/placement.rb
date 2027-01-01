# frozen_string_literal: true

module GitStack
  module Stack
    # Putting a branch on a parent the user named, along with every branch on it.
    #
    # A branch that joins another stack takes that one's anchor and mode (see `Members`).
    # On a trunk it is a stack by itself, and keeps its own.
    class Placement
      def initialize(branch, parent, topology)
        @branch = branch
        @parent = parent
        @topology = topology
      end

      # Dies unless the branch can go there. `verb` words the cycle error.
      def check!(verb)
        @topology.refuse_github_fork!(@parent, @branch)
        @topology.validate_new_parent!(@branch, @parent, verb)
        return unless @topology.tracked?(@parent) && Branch.new(@parent).github?

        fork = members.find { |name| @topology.children_of(name).length > 1 }
        return if fork.nil?

        Output.die("'#{fork}' has #{@topology.children_of(fork).join(", ")} on it, and '#{@parent}' is in a github stack, which must be linear")
        nil
      end

      # `err` is what to die with when the parent cannot be recorded.
      def make!(err)
        branch = Branch.new(@branch)
        was = branch.sync_mode
        branch.reparent!(@parent, err)
        return if @topology.trunk?(@parent)

        parent = Branch.new(@parent)
        joining = Members.new(members)
        joining.record_anchor(parent.anchor)
        joining.record_mode(parent.own_sync_mode)
        now = branch.sync_mode
        Output.info "'#{@branch}' is now in #{now} mode, like the stack it joined" if now != was
        nil
      end

      private

      def members = @topology.order_branches(@branch)
    end
  end
end
