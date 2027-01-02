# frozen_string_literal: true

module GitStack
  module Commands
    # Bring the stacks `Stack::Scope` names up to date with what they rest on: fetch,
    # drop the merged branches, heal the orphans, restack, and move the anchor it runs
    # under up to its trunk.
    class Sync < Command
      def initialize(args)
        super
        @all = Operands.flag?(args, "--all")
        @prune = Operands.flag?(args, "--prune")
        # The stacks to update and those of them replayed here. `run` fills these in, with
        # the workspace; `drop_merged!` replaces what dropping a branch makes stale.
        @roots = [""]
        @replayed = [""]
      end

      def accepts?(flag) = %w[--all --prune].include?(flag)

      def run
        original = Git::Head.branch
        # Planned from one snapshot, taken before the orphans are healed, which rewrites
        # config only.
        topology = Stack::Topology.load(Stack::Trunks.load)
        scope = Stack::Scope.for_sync(topology, original, @all)
        if Stack::RenamedParents.follow!(topology, scope.roots)
          topology = Stack::Topology.load(topology.trunks)
          scope = Stack::Scope.for_sync(topology, original, @all)
        end
        worktrees = Git::Worktrees.load(original)
        upstreams = Stack::TrunkRefs.upstreams(topology.trunks.names)
        fetches = Git::Fetches.new
        fetches.fetch_all(upstreams.remotes)
        @workspace = Stack::Workspace.new(topology, worktrees, Stack::TrunkRefs.from_upstreams(upstreams), original)

        # A github stack is moved to its remote's tips, with a check of its own, and
        # learns from GitHub what has merged. The others are replayed here.
        @roots = scope.roots
        @replayed = @roots.reject { Stack::Branch.new(it).github? }
        Stack::DeletedParents.new(@workspace).keep_commits!(@replayed)
        drop_merged!
        skipped = update_stacks!(fetches)

        Git::Head.return_to!(@workspace.home, "sync")
        advance_anchor(scope)
        Stack::Restacker.refuse_skipped!(skipped, "sync")
        info green("done.")
        nil
      end

      private

      # If any went, `@workspace`, `@roots` and `@replayed` are replaced, so the steps
      # after this one must read those and not a copy made before.
      def drop_merged!
        homes = Stack::MergedBranches.new(@workspace).drop!(@replayed)
        unless homes.empty?
          @prune ? prune!(homes) : tell_how_to_prune(homes)
          before = @workspace.topology
          # Pruning may have moved off a deleted branch.
          @workspace = @workspace.reload(Git::Head.branch)
          github = @roots.reject { @replayed.include?(it) }
          @replayed = surviving_roots(before, homes)
          @roots = @replayed + github
        end
        Stack::MergedBranches.new(@workspace).note_finished(@replayed)
        nil
      end

      def tell_how_to_prune(homes)
        names = homes.keys.map { Git.sh(it) }.join(" ")
        info "the branches are kept; delete them with: git branch -D #{names}"
        nil
      end

      def prune!(homes)
        homes.each_key do |branch|
          worktree = @workspace.worktrees.holder_of(branch)
          if worktree.found?
            warning "kept '#{branch}': worktree '#{worktree.path}' has it checked out"
            next
          end
          err = Git::Head.branch_or_empty == branch ? Git::Head.move_to(homes[branch] || "") : ""
          err = Stack::Branch.new(branch).delete_ref if err.empty?
          if err.empty?
            info "deleted branch #{green(branch)}"
          else
            warning "kept '#{branch}'. #{Git.says(err)}"
          end
        end
        nil
      end

      # The roots of what is left of the replayed stacks, as they were in `before`, once
      # `gone` are dropped: each branch whose parent now is not in there with it.
      def surviving_roots(before, gone)
        left = {}
        @replayed.each do |root|
          before.order_branches(root).each { |branch| left[branch] = true unless gone.key?(branch) }
        end
        left.keys.reject { |branch| left.key?(@workspace.topology.parent_of(branch)) }
      end

      # Returns the skipped branches, as `Stack::Restacker#restack` does.
      def update_stacks!(fetches)
        restacker = Stack::Restacker.new(@workspace, @replayed, heal_orphans: true, verb: "sync")
        restacker.refuse_uncommitted!(@replayed, "")

        skipped = []
        @roots.each do |root|
          info "syncing stack rooted at #{cyan(root)}"
          if Stack::Branch.new(root).github?
            intake = Github::Intake.new(root, @workspace)
            skipped.concat(intake.take_in!(fetches))
          else
            skipped.concat(restacker.restack(root))
          end
        end
        skipped
      end

      def advance_anchor(scope)
        anchor = scope.anchor
        return if anchor.empty?

        follow_anchor(anchor, @workspace.trunk_refs.ref_of(@workspace.topology.trunks.containing(anchor)))
        if scope.outside > 0
          info "note: left #{scope.outside} orphaned stack(s) outside anchor '#{anchor}' alone; run '#{PROG} sync --all' to heal them too"
        end
        nil
      end

      # Fast-forward `anchor` to `ref`, the trunk ref its stacks were restacked onto, so
      # a stack created on it next starts from there. Only a warning when it cannot:
      # commits on an anchor are the user's to keep.
      def follow_anchor(anchor, ref)
        distance = Git::Distance.between(ref, anchor)
        return if distance.behind == 0

        target = Git::Branches.label(ref)
        if distance.ahead > 0
          warning "leaving anchor '#{anchor}' where it is: it has #{distance.ahead} commit(s) of its own, so it cannot fast-forward to '#{target}'"
          return
        end

        worktree = @workspace.worktree_of(anchor)
        if worktree.found?
          busy = worktree.busy_reason
          unless busy.empty?
            warning "leaving anchor '#{anchor}' where it is: its worktree '#{worktree.path}' #{busy}"
            return
          end
          shown = anchor == @workspace.home ? "" : worktree.suffix
          info "fast-forwarding anchor #{cyan(anchor)} to #{cyan(target)}#{shown}"
          err = worktree.fast_forward(ref)
        else
          info "fast-forwarding anchor #{cyan(anchor)} to #{cyan(target)}"
          old = Git::Branches.tip_of(anchor)
          err = Git::Branches.move(anchor, Git::Commits.sha_of(ref), old)
        end
        warning "failed to fast-forward anchor '#{anchor}' to '#{target}'. #{Git.says(err)}" unless err.empty?
        nil
      end
    end
  end
end
