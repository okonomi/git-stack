# frozen_string_literal: true

module GitStack
  module Commands
    # Register anchors alongside the existing ones; with no arguments, list them.
    # Shaped like `Plant`.
    class Anchor < Command
      def initialize(args)
        @names = args
        nil
      end

      def run
        anchors = GitStack.configured_anchors
        if @names.empty?
          info(anchors.empty? ? "no anchor registered; run '#{PROG} anchor <branch>'" : "anchor(s): #{anchors.join(", ")}")
          return nil
        end

        trunks = check_names!(anchors)
        added = anchors + @names
        GitStack.set_anchors(added)
        @names.each do |name|
          # Adopting one anchor rewrites parents, so the topology is loaded again. None
          # that passed `check_names!` can sit on another, so it reads the same here.
          topology = StackRepository.load_topology(trunks)
          parent = standby_parent(name, trunks, topology)
          adopt_stacks!(name, parent, topology) unless parent.empty?
        end
        info "anchored #{green(@names.join(", "))}; anchor(s): #{added.join(", ")}"
        nil
      end

      private

      # Dies unless every name can become an anchor, before any of them does. Returns
      # the trunks it read.
      def check_names!(anchors)
        refs = GitStack.existing_branches
        trunks = GitStack.trunk_branches
        topology = StackRepository.load_topology(trunks)
        @names.each do |name|
          die("branch '#{name}' does not exist") unless refs.include?(name)
          die("trunk '#{name}' cannot be an anchor") if GitStack.is_trunk?(name, trunks)
          die("'#{name}' is already an anchor") if anchors.include?(name)
          refuse_adoption!(name, standby_parent(name, trunks, topology), trunks)
        end
        die("duplicate anchor in '#{@names.join(" ")}'") if @names.uniq.length != @names.length
        trunks
      end

      # What `name`'s stacks go onto once it is an anchor, or "" when it is in no stack.
      # Untracked, it can still be the parent of other branches.
      def standby_parent(name, trunks, topology)
        parent = topology.parent_of(name)
        return parent unless parent.empty? && !topology.children_of(name).empty?

        GitStack.containing_trunk(name, trunks)
      end

      # Dies unless `name`, stacked on `parent` (or "" when it is in no stack), only
      # marks where stacks start. Anything of its own would leave the graph with it,
      # while its children, moved to the trunk, still carried it.
      def refuse_adoption!(name, parent, trunks)
        return nil if parent.empty?

        die("'#{name}' is stacked on '#{parent}', not on a trunk; run '#{PROG} untrack' on it first") unless GitStack.is_trunk?(parent, trunks)

        # Against the upstream too, whether or not restacks use it: a standby branch is
        # often moved to the remote's trunk while the local one lags behind.
        known = ["refs/heads/#{parent}"]
        GitStack.upstream_rows([parent]).each do |row|
          up = GitStack.tab_field(row, 1)
          known << up if GitStack.git_ok("rev-parse --verify --quiet #{GitStack.sh(up)}")
        end
        own = GitStack.git_out("rev-list --count #{GitStack.branch_ref(name)} --not #{known.map { |ref| GitStack.sh(ref) }.join(" ")}")
        return nil if own == "0"

        die("'#{name}' has #{own} commit(s) that '#{parent}' does not, so it cannot be an anchor; " \
            "update '#{parent}' if it is behind, or move them to a branch of their own")
        nil
      end

      # Turn `anchor`, a branch stacks were grown on before it was registered, from
      # their parent into their anchor. Config only: the next `sync` moves them.
      def adopt_stacks!(anchor, parent, topology)
        mode = GitStack.git_out("config --get branch.#{GitStack.sh(anchor)}.stackSync")
        members = topology.order_branches(anchor).reject { |name| name == anchor }
        children = topology.children_of(anchor)
        children.each do |child|
          GitStack.reparent_past!(child, anchor, parent)
          # Kept on a stack's bottom branch, which each of these now is.
          next if mode.empty? || !GitStack.git_out("config --get branch.#{GitStack.sh(child)}.stackSync").empty?

          GitStack.set_sync_mode(child, mode)
        end
        members.each { |name| GitStack.set_anchor(name, anchor) }
        GitStack.untrack!(anchor)
        return nil if members.empty?

        GitStack.mark_anchor_used(anchor)
        info "moved #{green(children.join(", "))} from '#{anchor}' onto #{cyan(parent)}"
        nil
      end
    end
  end
end
