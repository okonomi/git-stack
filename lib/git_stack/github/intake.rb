# frozen_string_literal: true

module GitStack
  class Github
    # `sync` for one github stack: take in what GitHub did instead of restacking, since
    # GitHub rebases the stack itself when its bottom merges, and a local restack on top
    # would only fight it.
    class Intake
      def initialize(root, workspace)
        @root = root
        @workspace = workspace
        @topology = workspace.topology
        @trunk_refs = workspace.trunk_refs
        @remote = Stack::Push.remote_for(root)
        @skipped = []
        # Skipped branch -> why. A Hash, not a Set: Spinel's Set scans an Array on every
        # `include?`. The reason rather than `true`, which widens a Hash held in a field
        # to untyped.
        @blocked = {}
        # A dropped branch -> the parent its children now have.
        @moved_to = {}
      end

      # Returns the skipped branches, for `Stack::Restacker.refuse_skipped!`.
      def take_in!(fetches)
        return skip_all("it has no remote to fetch from") if @remote.empty?
        return skip_all("fetching its remote failed") unless fetches.fetch_once(@remote)

        owner = Github.owner
        @topology.order_branches(@root).each do |branch|
          take_in_branch!(branch, owner) if @topology.branch?(branch)
        end
        @skipped
      end

      private

      def skip_all(why)
        Output.warning "skipping github stack '#{@root}': #{why}"
        @topology.order_branches(@root)
      end

      # Drop `branch` if its pull request merged, else move it to its remote tip.
      def take_in_branch!(branch, owner)
        parent = parent_now(branch)
        return skip!(branch, "its parent '#{parent}' was skipped") if @blocked.key?(parent)

        Stack::Branch.new(branch).set_parent(parent) if parent != @topology.parent_of(branch)

        merged = Github.merged_pr(owner, branch)
        return leave_stack!(branch, parent, merged) unless merged.empty?

        tip = Git::Remotes.tip_of(@remote, branch)
        if tip.empty?
          Output.warning "'#{@remote}/#{branch}' does not exist; leaving '#{branch}' as it is"
          return
        end
        why = follow_remote!(branch, tip)
        return skip!(branch, why) unless why.empty?

        record_tip(branch, parent, tip)
      end

      # `branch`'s parent once the branches dropped so far are gone.
      def parent_now(branch)
        parent = @topology.parent_of(branch)
        parent = @topology.trunks.containing(branch) if !@topology.trunk?(parent) && !@topology.branch?(parent)
        # `to_s` here and in `leave_stack!`: without them `parent` and `@moved_to` widen
        # each other to untyped.
        parent = @moved_to[parent].to_s while @moved_to.key?(parent)
        parent
      end

      def skip!(branch, why)
        Output.warning "skipping '#{branch}': #{why}"
        @blocked[branch] = why
        @skipped << branch
        nil
      end

      # As `drop` would for a merged branch. Its ref is kept.
      #
      # Children first: cut off after `untrack!`, no later sync would reach them, as
      # they would be on a branch in no stack.
      def leave_stack!(branch, parent, number)
        @topology.children_of(branch).each { Stack::Branch.new(it).set_parent(parent) }
        Stack::Branch.new(branch).untrack!
        @moved_to[branch] = parent.to_s
        Output.info "'#{branch}': ##{number} merged; dropped it from the stack (the branch is kept; 'git branch -D #{branch}' removes it)"
        nil
      end

      # Move `branch` to `tip`, its remote tip, and return "" or why it could not.
      def follow_remote!(branch, tip)
        local = Git::Branches.tip_of(branch)
        return "" if local == tip

        # Safe to move only when nothing local would be lost: what git-stack last
        # pushed, or something the remote tip already contains.
        unless local == Stack::Branch.new(branch).pushed ||
               Git::Commits.ancestor?(Git::Rev.new(local), Git::Rev.new(tip))
          return "it has commits not on '#{@remote}/#{branch}'; " \
                 "run '#{PROG} submit' to push them, or reset it to '#{@remote}/#{branch}'"
        end
        why = move_ref!(branch, tip, local)
        Output.info "'#{branch}': took in #{Color.cyan("#{@remote}/#{branch}")} as GitHub left it" if why.empty?
        why
      end

      # Returns "" or why it could not.
      def move_ref!(branch, sha, old)
        worktree = @workspace.worktree_of(branch)
        unless worktree.found?
          return "" if Git::Branches.move(branch, sha, old).empty?

          return "its ref moved while this ran"
        end
        busy = worktree.busy_reason
        return "its worktree '#{worktree.path}' #{busy}" unless busy.empty?

        err = worktree.reset(sha)
        err.empty? ? "" : "resetting it in '#{worktree.path}' failed. #{Git.says(err)}"
      end

      # Re-record the base and the pushed SHA on the remote tip, or the next restack
      # would replay from a base GitHub's rebase left behind.
      def record_tip(branch, parent, tip)
        recorded = Stack::Branch.new(branch)
        recorded.set_pushed(tip)
        recorded.set_base(base_under(Git::Rev.new(tip), @trunk_refs.ref_of(parent), recorded.base))
        nil
      end

      # Where the commits of the branch at `tip` begin, `recorded` being its base so far.
      #
      # Not always the merge-base when `ref`, the parent's, is not below `tip`: a parent
      # that GitHub rewrote or squashed left its old commits there, and the recorded base
      # is above them.
      def base_under(tip, ref, recorded)
        return Git::Commits.sha_of(ref) if Git::Commits.ancestor?(ref, tip)

        fork = Git::Commits.merge_base(ref, tip)
        return fork if recorded.empty? || !Git::Commits.ancestor?(Git::Rev.new(recorded), tip)

        # Below the fork once GitHub merged the trunk into the branch.
        Git::Commits.ancestor?(Git::Rev.new(recorded), Git::Rev.new(fork)) ? fork : recorded
      end
    end
  end
end
