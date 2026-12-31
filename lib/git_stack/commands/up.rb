# frozen_string_literal: true

module GitStack
  module Commands
    # Check out the branch stacked on the current one: the only one, or the one named.
    class Up < Command
      def initialize(args)
        @want = GitStack.arg0(args)
        # Where the command starts; `run` fills these in.
        @branch = ""
        @trunks = [""]
        @anchored = false
        nil
      end

      def run
        @branch = GitStack.current_branch
        @trunks = GitStack.trunk_branches
        # An anchor has no children in the graph; its stacks stand in for them.
        @anchored = GitStack.configured_anchors.include?(@branch)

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
        GitStack.checkout!(@want)
        nil
      end

      def step_up
        children = @anchored ? anchor_roots : menu_children
        die("no branch stacked on top of '#{@branch}'") if children.empty?

        if children.length == 1
          GitStack.checkout!(children[0])
          return nil
        end

        info "'#{@branch}' has multiple #{@anchored ? "stacks" : "children"}; pick one:"
        children.each do |child|
          info "  #{PROG} up #{child}"
        end
        exit 1
      end

      def anchor_roots
        GitStack.anchor_stacks(StackRepository.load_topology(@trunks), GitStack.anchor_memberships, @branch, @trunks)
      end

      # The branches the menu offers: the recorded children, plus, for a trunk, the
      # detached roots `tree` draws under it -- stacks whose parent was untracked or
      # deleted (#85). Only the roots `containing_trunk` assigns to this trunk, as
      # `cmd_tree` places them, or `up` from `main` would check out a stack built on
      # `develop` (#91).
      #
      # Live roots only: a phantom would reach `checkout!` and fail in git's words, not
      # ours. `containing_trunk` runs last because it costs a `rev-list` per trunk.
      #
      # `select`/`concat` are safe here only because both receivers are inferred as
      # `Array[String]`. Off a concrete receiver they compile and pass
      # `spin test`, then die in the shipped binary; test/binary_test.sh drives this
      # path on the compiled artifact.
      def menu_children
        topology = StackRepository.load_topology(@trunks)
        children = topology.children_of(@branch)
        return children unless GitStack.is_trunk?(@branch, @trunks)

        ours = topology.live_detached_roots.select { |root| GitStack.containing_trunk(root, @trunks) == @branch }
        children.concat(ours)
      end

      # What `up <name>` accepts: the menu's list plus every other trunk's detached
      # roots. Naming a branch is not the silent jump the menu's
      # `containing_trunk` gate prevents, and refusing a row `tree` drew would bring
      # #85 back.
      def named_children
        topology = StackRepository.load_topology(@trunks)
        children = topology.children_of(@branch)
        return children unless GitStack.is_trunk?(@branch, @trunks)

        children.concat(topology.live_detached_roots)
      end
    end
  end
end
