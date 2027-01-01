# frozen_string_literal: true

module GitStack
  module Stack
    # Putting a branch on a parent the user named, along with every branch on it.
    #
    # A stack's anchor and mode are recorded on each of its branches, so a branch that
    # joins another stack takes that one's. On a trunk it is a stack by itself, and
    # keeps its own.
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
        take_anchor(parent.anchor)
        take_mode(parent.own_sync_mode)
        now = branch.sync_mode
        Output.info "'#{@branch}' is now in #{now} mode, like the stack it joined" if now != was
        nil
      end

      private

      def members = @topology.order_branches(@branch)

      # Picked before the first write, after which each read would ask git again.
      def take_anchor(anchor)
        members.reject { Branch.new(it).anchor == anchor }.each do |name|
          member = Branch.new(name)
          anchor.empty? ? member.clear_anchor : member.set_anchor(anchor)
        end
        nil
      end

      def take_mode(mode)
        members.reject { Branch.new(it).own_sync_mode == mode }.each do |name|
          member = Branch.new(name)
          mode.empty? ? member.clear_sync_mode : member.set_sync_mode(mode)
        end
        nil
      end
    end
  end
end
