# frozen_string_literal: true

module GitStack
  module Commands
    class Track < Command
      def initialize(args)
        super
        @named_parent = Operands.arg0(args)
      end

      def max_operands = 1

      def run
        branch = Git::Head.branch
        trunks = Stack::Trunks.load
        raise Error, "cannot track trunk '#{branch}'" if trunks.member?(branch)

        Stack::Anchors.refuse_child!(branch, "track")
        # The trunk its history rests on, not just the primary.
        parent = @named_parent.empty? ? trunks.containing(branch) : @named_parent
        Stack::Anchors.refuse_parent!(parent)
        topology = Stack::Topology.load(trunks)
        refuse_move!(branch, parent, topology) if @named_parent.empty?
        placement = Stack::Placement.new(Stack::Branch.new(branch), Stack::Branch.new(parent), topology)
        placement.check!("tracking it")
        joined = placement.make!
        info "'#{branch}' is now in #{joined} mode, like the stack it joined" unless joined.empty?
        info "tracking '#{branch}' on top of '#{parent}'"
        nil
      end

      private

      # Raises if `trunk`, which the user did not name, would replace a parent that is
      # still there: the commits of the branches between would pass to this one.
      def refuse_move!(branch, trunk, topology)
        parent = topology.parent_of(branch)
        return if parent == trunk || !topology.branch?(parent)

        raise Error, "'#{branch}' is already stacked on '#{parent}'; to move it, run '#{PROG} parent <branch>'"
      end
    end
  end
end
