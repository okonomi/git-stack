# frozen_string_literal: true

module GitStack
  module Commands
    # Bring the stacks `Stack::Scope` names up to date with what they rest on: fetch,
    # drop the merged branches, heal the orphans, restack, and move the anchor it runs
    # under up to its trunk.
    class Sync < Command
      def initialize(args)
        @all = Operands.flag?(args, "--all")
        @prune = Operands.flag?(args, "--prune")
        # The stacks to update and those of them replayed here. `run` fills these in, with
        # the workspace; `drop_merged!` replaces what dropping a branch makes stale.
        @roots = [""]
        @replayed = [""]
        nil
      end

      def run
        original = Git::Head.branch
        # Planned from one pre-heal snapshot; the heal rewrites config only.
        topology = Stack::Repository.load_topology(Stack::Trunks.load)
        scope = Stack::Scope.for_sync(topology, original, @all)
        worktrees = Git::Worktrees.load(original)
        upstreams = Stack::TrunkRefs.rows(topology.trunks.names)
        fetches = Git::Fetches.new
        fetches.fetch_trunks(upstreams)
        @workspace = Stack::Workspace.new(topology, worktrees, Stack::TrunkRefs.from_rows(upstreams), original)

        # A github stack is moved to its remote's tips, with a check of its own, and
        # learns from GitHub what has merged. The others are replayed here.
        @roots = scope.roots
        @replayed = @roots.reject { |root| Stack::Config.sync_mode_of(root) == "github" }
        drop_merged!
        skipped = update_stacks!(fetches)

        Git::Head.return_to!(@workspace.home, "sync")
        advance_anchor(scope)
        Stack::Restacker.report_skipped!(skipped, "sync")
        info green("done.")
        nil
      end

      private

      # Drop the merged branches out of the replayed stacks. If any went, `@workspace`,
      # `@roots` and `@replayed` are replaced, so the steps after this one must read those
      # and not a copy made before. `run`'s `scope` stays as planned: only its anchor and
      # its count of orphans are read later.
      def drop_merged!
        homes = Stack::MergedBranches.new(@workspace).drop!(@replayed)
        unless homes.empty?
          @prune ? prune!(homes) : tell_how_to_prune(homes)
          before = @workspace.topology
          # Pruning may have moved off a deleted branch.
          @workspace = @workspace.reload(Git::Head.branch)
          github = @roots.reject { |root| @replayed.include?(root) }
          @replayed = surviving_roots(before, homes)
          @roots = @replayed + github
        end
        Stack::MergedBranches.new(@workspace).note_finished(@replayed)
        nil
      end

      def tell_how_to_prune(homes)
        names = homes.keys.map { |branch| Git.sh(branch) }.join(" ")
        info "the branches are kept; delete them with: git branch -D #{names}"
        nil
      end

      # Delete the refs of the `homes` branches.
      def prune!(homes)
        homes.keys.each do |branch|
          wt = @workspace.worktrees.holder_of(branch)
          unless wt.empty?
            info "warning: kept '#{branch}': worktree '#{wt}' has it checked out"
            next
          end
          err = Git::Head.branch_or_empty == branch ? Git.error("checkout #{Git.sh(homes[branch])}") : ""
          err = Git.error("branch -D #{Git.sh(branch)}") if err.empty?
          if err.empty?
            info "deleted branch #{green(branch)}"
          else
            info "warning: kept '#{branch}'. #{Git.says(err)}"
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

      # Returns the skipped branches, one per line, as `Stack::Restacker#restack` does.
      def update_stacks!(fetches)
        restacker = Stack::Restacker.new(@workspace, true, "sync")
        restacker.refuse_uncommitted!(@replayed, "")

        skipped = ""
        @roots.each do |root|
          info "syncing stack rooted at #{cyan(root)}"
          if Stack::Config.sync_mode_of(root) == "github"
            intake = Github::Intake.new(root, @workspace)
            skipped = "#{skipped}#{intake.take_in!(fetches)}"
          else
            skipped = "#{skipped}#{restacker.restack(root)}"
          end
        end
        skipped
      end

      # Move the anchor `scope` runs under, if any, up to its trunk, and say how
      # many orphans were left out.
      def advance_anchor(scope)
        anchor = scope.anchor
        return nil if anchor.empty?

        follow_anchor(anchor, @workspace.trunk_refs.ref_of(@workspace.topology.trunks.containing(anchor)))
        if scope.outside > 0
          info "note: left #{scope.outside} orphaned stack(s) outside anchor '#{anchor}' alone; run '#{PROG} sync --all' to heal them too"
        end
        nil
      end

      # Fast-forward `anchor` to `ref`, the trunk ref its stacks were restacked onto,
      # so a stack created on it next starts from there.
      #
      # Only ever a fast-forward, and a warning rather than a failure when that is not
      # possible: the anchor is not a stack branch, so nothing of the user's is
      # replayed onto it, and commits on it are theirs to keep.
      #
      # Checked out, here or in another worktree, it is merged there (see
      # `Stack::Workspace#path_of`). Otherwise `update-ref` with the old value, which
      # fails rather than clobbers a concurrent move.
      def follow_anchor(anchor, ref)
        behind, ahead = Git::AheadBehind.of(ref, anchor)
        return nil if behind == 0

        target = Git::Branches.label(ref)
        if ahead > 0
          info "warning: leaving anchor '#{anchor}' where it is: it has #{ahead} commit(s) of its own, so it cannot fast-forward to '#{target}'"
          return nil
        end

        wt = @workspace.path_of(anchor)
        if wt.empty?
          info "fast-forwarding anchor #{cyan(anchor)} to #{cyan(target)}"
          old = Git.out("rev-parse #{Git::Branches.ref(anchor)}")
          err = Git.error("update-ref #{Git.sh("refs/heads/#{anchor}")} #{Git.sh(Git.out("rev-parse #{Git.sh(ref)}"))} #{Git.sh(old)}")
        else
          busy = Git::Worktrees.busy_reason(wt)
          unless busy.empty?
            info "warning: leaving anchor '#{anchor}' where it is: its worktree '#{wt}' #{busy}"
            return nil
          end
          shown = anchor == @workspace.home ? "" : Git::Worktrees.suffix(wt)
          info "fast-forwarding anchor #{cyan(anchor)} to #{cyan(target)}#{shown}"
          err = Git.error("#{Git::Worktrees.at(wt)}merge --ff-only --quiet #{Git.sh(ref)}")
        end
        info "warning: failed to fast-forward anchor '#{anchor}' to '#{target}'. #{Git.says(err)}" unless err.empty?
        nil
      end
    end
  end
end
