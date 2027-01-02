# frozen_string_literal: true

module GitStack
  module Commands
    class Up < Command
      def initialize(args)
        super
        @want = Operands.arg0(args)
        # Where the command starts; `run` fills these in.
        @branch = ""
        @trunks = Stack::Trunks.new([""])
        @anchored = false
      end

      def max_operands = 1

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
        raise Error, "no branch stacked on top of '#{@branch}'" if children.empty?
        raise Error, "'#{@want}' is not stacked directly on '#{@branch}'" unless children.include?(@want)

        Git::Head.checkout!(@want)
        nil
      end

      def step_up
        children = @anchored ? anchor_roots : menu_children
        raise Error, "no branch stacked on top of '#{@branch}'" if children.empty?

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

      # For a trunk, also the detached roots `tree` draws under it, and no other
      # trunk's: `up` from `main` must not check out a stack built on `develop` (#85,
      # #91).
      #
      # `select`/`concat` need a receiver typed `Array[String]`. On anything wider they
      # pass `spin test` and die in the shipped binary.
      def menu_children
        topology = Stack::Repository.load_topology(@trunks)
        children = topology.children_of(@branch)
        return children unless @trunks.member?(@branch)

        ours = topology.live_detached_roots.select { |root| @trunks.containing(root) == @branch }
        children.concat(ours)
      end

      # The detached roots of every trunk: naming one is no silent jump, and refusing a
      # row `tree` drew would leave the two disagreeing (#85).
      def named_children
        topology = Stack::Repository.load_topology(@trunks)
        children = topology.children_of(@branch)
        return children unless @trunks.member?(@branch)

        children.concat(topology.live_detached_roots)
      end
    end
  end
end
