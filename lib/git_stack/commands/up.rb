# frozen_string_literal: true

module GitStack
  module Commands
    # Check out the branch stacked on the current one: the only one, or the one named.
    class Up < Command
      def max_operands = 1

      def initialize(args)
        @want = Operands.arg0(args)
        # Where the command starts; `run` fills these in.
        @branch = ""
        @trunks = Stack::Trunks.new([""])
        @anchored = false
      end

      def run
        @branch = Git::Head.branch
        @trunks = Stack::Trunks.load
        # An anchor has no children in the graph; its stacks stand in for them.
        @anchored = Stack::Anchors.configured.include?(@branch)

        if @want.empty?
          step_up
        else
          step_up_to_named
        end
        nil
      end

      private

      def step_up_to_named
        children = @anchored ? anchor_roots : named_children
        # The menu path's wording: "'x' is not stacked..." would imply some other name
        # would have worked.
        die("no branch stacked on top of '#{@branch}'") if children.empty?
        die("'#{@want}' is not stacked directly on '#{@branch}'") unless children.include?(@want)
        Git::Head.checkout!(@want)
        nil
      end

      def step_up
        children = @anchored ? anchor_roots : menu_children
        die("no branch stacked on top of '#{@branch}'") if children.empty?

        if children.length == 1
          Git::Head.checkout!(children.first)
          return
        end

        info "'#{@branch}' has multiple #{@anchored ? "stacks" : "children"}; pick one:"
        children.each do |child|
          info "  #{PROG} up #{child}"
        end
        exit 1
      end

      def anchor_roots
        topology = Stack::Repository.load_topology(@trunks)
        Stack::AnchorMemberships.load.stacks_on(@branch, topology)
      end

      # The branches the menu offers: the recorded children, plus, for a trunk, the
      # detached roots `tree` draws under it -- stacks whose parent was untracked or
      # deleted (#85). Only the roots `Stack::Trunks#containing` assigns to this trunk, as
      # `Tree` places them, or `up` from `main` would check out a stack built on
      # `develop` (#91).
      #
      # Live roots only: a phantom would reach `Git::Head.checkout!` and fail in git's
      # words, not ours. `Stack::Trunks#containing` runs last because it costs a
      # `rev-list` per trunk.
      #
      # `select`/`concat` are safe here only because both receivers are inferred as
      # `Array[String]`. Off a concrete receiver they compile and pass
      # `spin test`, then die in the shipped binary; test/binary_test.sh drives this
      # path on the compiled artifact.
      def menu_children
        topology = Stack::Repository.load_topology(@trunks)
        children = topology.children_of(@branch)
        return children unless @trunks.member?(@branch)

        ours = topology.live_detached_roots.select { |root| @trunks.containing(root) == @branch }
        children.concat(ours)
      end

      # What `up <name>` accepts: the menu's list plus every other trunk's detached
      # roots. Naming a branch is not the silent jump the menu's
      # `Stack::Trunks#containing` gate prevents, and refusing a row `tree` drew would
      # bring #85 back.
      def named_children
        topology = Stack::Repository.load_topology(@trunks)
        children = topology.children_of(@branch)
        return children unless @trunks.member?(@branch)

        children.concat(topology.live_detached_roots)
      end
    end
  end
end
