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
        return unless @topology.tracked?(@parent) && Config.github?(@parent)

        fork = members.find { |name| @topology.children_of(name).length > 1 }
        return if fork.nil?

        Output.die("'#{fork}' has #{@topology.children_of(fork).join(", ")} on it, and '#{@parent}' is in a github stack, which must be linear")
        nil
      end

      # `err` is what to die with when the parent cannot be recorded.
      def make!(err)
        was = Config.sync_mode_of(@branch)
        Config.reparent!(@branch, @parent, err)
        return if @topology.trunk?(@parent)

        take_anchor(Config.anchor_of(@parent))
        take_mode(Config.own_sync_mode_of(@parent))
        now = Config.sync_mode_of(@branch)
        Output.info "'#{@branch}' is now in #{now} mode, like the stack it joined" if now != was
        nil
      end

      private

      def members = @topology.order_branches(@branch)

      # Picked before the first write, after which each read would ask git again.
      def take_anchor(anchor)
        members.reject { Config.anchor_of(it) == anchor }.each do |name|
          anchor.empty? ? Config.clear_anchor(name) : Config.set_anchor(name, anchor)
        end
        nil
      end

      def take_mode(mode)
        members.reject { Config.own_sync_mode_of(it) == mode }.each do |name|
          mode.empty? ? Config.clear_sync_mode(name) : Config.set_sync_mode(name, mode)
        end
        nil
      end
    end
  end
end
