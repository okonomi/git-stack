# frozen_string_literal: true

module GitStack
  module Commands
    # Register anchors alongside the existing ones; with no arguments, list them.
    class Anchor < Command
      def initialize(args)
        super
        @names = args
      end

      def max_operands = -1

      def run
        return info(Stack::Anchors.summary) if @names.empty?

        anchors = Stack::Anchors.configured
        trunks = check_names!(anchors)
        added = anchors + @names
        @names.each do |name|
          # Loaded for each: adopting an anchor rewrites parents.
          topology = Stack::Topology.load(trunks)
          parent = standby_parent(name, topology)
          adopt_stacks!(name, parent, topology) unless parent.empty?
          # Only now: once it is listed, running this again is refused.
          Stack::Anchors.register([name])
        end
        info "anchored #{green(@names.join(", "))}; anchor(s): #{added.join(", ")}"
        nil
      end

      private

      # Raises unless every name can become an anchor, before any of them does. Returns
      # the trunks it read.
      def check_names!(anchors)
        refs = Git::Branches.all
        trunks = Stack::Trunks.load
        topology = Stack::Topology.load(trunks)
        @names.each do |name|
          raise Error, "branch '#{name}' does not exist" unless refs.include?(name)
          raise Error, "trunk '#{name}' cannot be an anchor" if trunks.member?(name)
          raise Error, "'#{name}' is already an anchor" if anchors.include?(name)

          refuse_adoption!(name, standby_parent(name, topology), trunks)
        end
        raise Error, "duplicate anchor in '#{@names.join(" ")}'" if @names.uniq.length != @names.length

        trunks
      end

      # What `name`'s stacks go onto once it is an anchor, or "" when it is in no stack.
      # Untracked, it can still be the parent of other branches.
      def standby_parent(name, topology)
        parent = topology.parent_of(name)
        return parent unless parent.empty? && !topology.children_of(name).empty?

        topology.trunks.containing(name)
      end

      # Raises unless `name` only marks where stacks start. Commits of its own would leave
      # the graph with it, while its children, moved to the trunk, still carried them.
      def refuse_adoption!(name, parent, trunks)
        return if parent.empty?

        raise Error, "'#{name}' is stacked on '#{parent}', not on a trunk; run '#{PROG} untrack' on it first" unless trunks.member?(parent)

        # Against the upstream too, whether or not restacks use it: a standby branch is
        # often moved to the remote's trunk while the local one lags behind.
        known = [Git::Branches.ref(parent)]
        up = Git::Upstreams.load([parent]).ref_of(parent)
        known << up unless up.empty? || Git::Commits.sha_of(Git::Rev.new(up)).empty?
        own = Git::Commits.count_beyond(Git::Rev.branch(name), known)
        return if own == 0

        raise Error, "'#{name}' has #{own} commit(s) that '#{parent}' does not, so it cannot be an anchor; " \
                     "update '#{parent}' if it is behind, or move them to a branch of their own"
      end

      # Turn `anchor`, a branch stacks were grown on before it was registered, from
      # their parent into their anchor. Config only: the next `sync` moves them.
      #
      # A child is moved last, as it is then no longer found here, should this be
      # interrupted and run again.
      def adopt_stacks!(anchor, parent, topology)
        adopted = Stack::Branch.new(anchor)
        mode = adopted.own_sync_mode
        members = topology.order_branches(anchor).reject { |name| name == anchor }
        children = topology.children_of(anchor)
        adopted.mark_anchor_used unless members.empty?
        Stack::Members.new(members).record_anchor(anchor)
        children.each do |name|
          child = Stack::Branch.new(name)
          # Untracking `anchor` below deletes its mode, so a stack whose root has none
          # takes it first.
          unless mode.empty? || !child.own_sync_mode.empty?
            Stack::Members.new(topology.order_branches(name)).record_mode(mode)
          end
          child.reparent_past!(anchor, parent)
        end
        adopted.untrack!
        return if members.empty?

        info "moved #{green(children.join(", "))} from '#{anchor}' onto #{cyan(parent)}"
        nil
      end
    end
  end
end
