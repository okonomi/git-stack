# frozen_string_literal: true

module GitStack
  module Commands
    # Bring the stacks `StackScope` names up to date with what they rest on: fetch,
    # drop the merged branches, heal the orphans, restack, and move the anchor it runs
    # under up to its trunk.
    class Sync < Command
      def initialize(args)
        @all = GitStack.has_flag?(args, "--all")
        @prune = GitStack.has_flag?(args, "--prune")
        # The branch to end on, the trunks, the stacks to update and those of them
        # replayed here. `run` fills these in, with the topology, the worktrees and the
        # trunk refs; `drop_merged!` replaces what dropping a branch makes stale.
        @original = ""
        @trunks = [""]
        @roots = [""]
        @replayed = [""]
        nil
      end

      def run
        @original = GitStack.current_branch
        @trunks = GitStack.trunk_branches
        # Planned from one pre-heal snapshot; the heal rewrites config only.
        @topology = StackRepository.load_topology(@trunks)
        scope = StackScope.for_sync(@topology, @original, @trunks, @all)
        @worktrees = Worktrees.load(@original)
        upstreams = GitStack.trunk_upstream_rows(@trunks)
        # remote -> "ok"/"failed", shared by every fetch below (see `fetch_once`).
        fetched = GitStack.fetch_trunk_remotes(upstreams)
        @trunk_refs = TrunkRefs.from_rows(upstreams)

        # A github stack is moved to its remote's tips, with a check of its own, and
        # learns from GitHub what has merged. The others are replayed here.
        @roots = scope.roots
        @replayed = @roots.reject { |root| GitStack.sync_mode_of(root) == "github" }
        drop_merged!
        skipped = update_stacks!(fetched)

        GitStack.return_home!(@original, "sync")
        advance_anchor(scope)
        GitStack.report_skipped!(skipped, "sync")
        info green("done.")
        nil
      end

      private

      # Drop the merged branches out of the replayed stacks. If any went, `@topology`,
      # `@roots`, `@replayed` and `@original` are replaced, so the steps after this one
      # must read those and not a copy made before. `run`'s `scope` stays as planned:
      # only its anchor and its count of orphans are read later.
      def drop_merged!
        homes = MergedBranches.new(@trunks, @topology, @trunk_refs).drop!(@replayed)
        unless homes.empty?
          @prune ? prune!(homes) : tell_how_to_prune(homes)
          # Pruning may have moved off a deleted branch.
          @original = GitStack.current_branch
          before = @topology
          @topology = StackRepository.load_topology(@trunks)
          github = @roots.reject { |root| @replayed.include?(root) }
          @replayed = surviving_roots(before, homes)
          @roots = @replayed + github
        end
        MergedBranches.new(@trunks, @topology, @trunk_refs).note_finished(@replayed)
        nil
      end

      def tell_how_to_prune(homes)
        names = homes.keys.map { |branch| GitStack.sh(branch) }.join(" ")
        info "the branches are kept; delete them with: git branch -D #{names}"
        nil
      end

      # Delete the refs of the `homes` branches.
      def prune!(homes)
        homes.keys.each do |branch|
          wt = @worktrees.holder_of(branch)
          unless wt.empty?
            info "warning: kept '#{branch}': worktree '#{wt}' has it checked out"
            next
          end
          err = GitStack.current_branch_or_empty == branch ? GitStack.git_error("checkout #{GitStack.sh(homes[branch])}") : ""
          err = GitStack.git_error("branch -D #{GitStack.sh(branch)}") if err.empty?
          if err.empty?
            info "deleted branch #{green(branch)}"
          else
            info "warning: kept '#{branch}'. #{GitStack.git_says(err)}"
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
        left.keys.reject { |branch| left.key?(@topology.parent_of(branch)) }
      end

      # Returns the skipped branches, one per line, as `StackRestacker#restack` does.
      def update_stacks!(fetched)
        restacker = StackRestacker.new(@trunks, @topology, @worktrees, @trunk_refs, @original, true, "sync")
        restacker.refuse_uncommitted!(@replayed, "")

        skipped = ""
        @roots.each do |root|
          info "syncing stack rooted at #{cyan(root)}"
          if GitStack.sync_mode_of(root) == "github"
            intake = GithubIntake.new(root, @trunks, @topology, @worktrees, @trunk_refs, @original)
            skipped = "#{skipped}#{intake.take_in!(fetched)}"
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

        follow_anchor(anchor, @trunk_refs.ref_of(GitStack.containing_trunk(anchor, @trunks)))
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
      # Checked out -- here, being `@original`, or in another worktree -- it is merged
      # there, since git refuses to move a branch under a worktree.
      # Otherwise `update-ref` with the old value, which fails rather than clobbers a
      # concurrent move.
      def follow_anchor(anchor, ref)
        behind, ahead = GitStack.ahead_behind(ref, anchor)
        return nil if behind == 0

        target = GitStack.ref_label(ref)
        if ahead > 0
          info "warning: leaving anchor '#{anchor}' where it is: it has #{ahead} commit(s) of its own, so it cannot fast-forward to '#{target}'"
          return nil
        end

        wt = anchor == @original ? GitStack.git_out("rev-parse --show-toplevel") : @worktrees.holder_of(anchor)
        if wt.empty?
          info "fast-forwarding anchor #{cyan(anchor)} to #{cyan(target)}"
          old = GitStack.git_out("rev-parse #{GitStack.branch_ref(anchor)}")
          err = GitStack.git_error("update-ref #{GitStack.sh("refs/heads/#{anchor}")} #{GitStack.sh(GitStack.git_out("rev-parse #{GitStack.sh(ref)}"))} #{GitStack.sh(old)}")
        else
          busy = GitStack.worktree_busy_reason(wt)
          unless busy.empty?
            info "warning: leaving anchor '#{anchor}' where it is: its worktree '#{wt}' #{busy}"
            return nil
          end
          shown = anchor == @original ? "" : GitStack.worktree_suffix(wt)
          info "fast-forwarding anchor #{cyan(anchor)} to #{cyan(target)}#{shown}"
          err = GitStack.git_error("#{GitStack.worktree_at(wt)}merge --ff-only --quiet #{GitStack.sh(ref)}")
        end
        info "warning: failed to fast-forward anchor '#{anchor}' to '#{target}'. #{GitStack.git_says(err)}" unless err.empty?
        nil
      end
    end
  end
end
