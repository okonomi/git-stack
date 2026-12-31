# frozen_string_literal: true

module GitStack
  class Github
    # `sync` for one github stack: take in what GitHub did instead of restacking
    # (ADR 0001 D5), since GitHub rebases the stack itself when its bottom merges,
    # and a local restack on top would only fight it.
    class Intake
      def initialize(root, workspace)
        @root = root
        @workspace = workspace
        @topology = workspace.topology
        @trunk_refs = workspace.trunk_refs
        @remote = Stack::Push.remote_for(root)
        @owner = ""
        @skipped = ""
        # Skipped branch -> why. A Hash for `key?`, not a Set: see `climb_to_root`. The
        # reason rather than `true`, which widens a Hash held in a field to untyped.
        @blocked = {}
        # A dropped branch -> the parent its children now have.
        @moved_to = {}
      end

      # Returns the skipped branches, packed, for `Stack::Restacker.report_skipped!`.
      def take_in!(fetches)
        unless !@remote.empty? && fetches.fetch_once(@remote)
          Output.info "warning: skipping github stack '#{@root}': fetching its remote failed"
          return Rows.pack(@topology.order_branches(@root))
        end
        @owner = Github.api("#{Github::REPO} --jq .owner.login")
        @topology.order_branches(@root).each do |branch|
          take_in_branch!(branch) if @topology.branch?(branch)
        end
        @skipped
      end

      # Drop `branch` if its pull request merged, else move it to its remote tip. Parents
      # come first, so a parent's verdict is in before its children are reached.
      def take_in_branch!(branch)
        parent = parent_now(branch)
        return skip!(branch, "its parent '#{parent}' was skipped") if @blocked.key?(parent)

        Stack::Config.set_parent(branch, parent) if parent != @topology.parent_of(branch)

        pr = Github.last_pr(@owner, branch)
        return leave_stack!(branch, parent, Rows.head(pr)) unless Rows.field(pr, 2).empty?

        tip = Git.out("rev-parse --verify --quiet #{Git.sh("refs/remotes/#{@remote}/#{branch}")}")
        if tip.empty?
          Output.info "warning: '#{@remote}/#{branch}' does not exist; leaving '#{branch}' as it is"
          return nil
        end
        why = follow_remote!(branch, tip)
        return skip!(branch, why) unless why.empty?

        record_tip(branch, parent, tip)
      end

      # `branch`'s parent once the branches dropped so far are gone, or its trunk when
      # the recorded one no longer exists.
      def parent_now(branch)
        parent = @topology.parent_of(branch)
        parent = @topology.trunks.containing(branch) if !@topology.trunk?(parent) && !@topology.branch?(parent)
        # `to_s` here and in `leave_stack!`: without them `parent` and `@moved_to` widen
        # each other to untyped.
        parent = @moved_to[parent].to_s while @moved_to.key?(parent)
        parent
      end

      # Leave `branch` as it is, and with it the branches above, as `restack` does for a
      # busy worktree.
      def skip!(branch, why)
        Output.info "warning: skipping '#{branch}': #{why}"
        @blocked[branch] = why
        @skipped = "#{@skipped}#{branch}\n"
        nil
      end

      # As `drop` would for a merged branch: its children reconnect to its parent. Its
      # ref is kept.
      def leave_stack!(branch, parent, number)
        Stack::Config.untrack!(branch)
        @moved_to[branch] = parent.to_s
        @topology.children_of(branch).each { |child| Stack::Config.set_parent(child, parent) }
        Output.info "'#{branch}': ##{number} merged; dropped it from the stack (the branch is kept; 'git branch -D #{branch}' removes it)"
        nil
      end

      # Move `branch` to `tip`, its remote tip, and return "" or why it could not.
      def follow_remote!(branch, tip)
        local = Git.out("rev-parse #{Git::Branches.ref(branch)}")
        return "" if local == tip

        # Safe to move only when nothing local would be lost: what git-stack last
        # pushed, or something the remote tip already contains.
        unless local == Stack::Config.pushed_of(branch) ||
               Git.ancestor?(Git.sh(local), Git.sh(tip))
          return "it has commits not on '#{@remote}/#{branch}'; " \
                 "run '#{PROG} submit' to push them, or reset it to '#{@remote}/#{branch}'"
        end
        why = move_ref!(branch, tip, local)
        Output.info "'#{branch}': took in #{Output.cyan("#{@remote}/#{branch}")} as GitHub left it" if why.empty?
        why
      end

      # Move `branch` from `old` to `sha`, where it is checked out if it is, and
      # return "" or why it could not. `reset --keep` there, not `--hard`: it refuses
      # rather than discards a local change the move would touch.
      def move_ref!(branch, sha, old)
        wt = @workspace.path_of(branch)
        if wt.empty?
          return "" if Git.ok?("update-ref #{Git.sh("refs/heads/#{branch}")} #{Git.sh(sha)} #{Git.sh(old)}")

          return "its ref moved while this ran"
        end
        busy = Git::Worktrees.busy_reason(wt)
        return "its worktree '#{wt}' #{busy}" unless busy.empty?

        err = Git.error("#{Git::Worktrees.at(wt)}reset --quiet --keep #{Git.sh(sha)}")
        err.empty? ? "" : "resetting it in '#{wt}' failed. #{Git.says(err)}"
      end

      # Re-record the base and the pushed SHA on the remote tip, or the next restack
      # would replay from a base GitHub's rebase left behind.
      def record_tip(branch, parent, tip)
        Git::Config.set("branch.#{branch}.stackPushed", tip)
        ref = @trunk_refs.ref_of(parent)
        on_parent = Git.ancestor?(Git.sh(ref), Git.sh(tip))
        base = on_parent ? "rev-parse #{Git.sh(ref)}" : "merge-base #{Git.sh(ref)} #{Git.sh(tip)}"
        Stack::Config.set_base(branch, Git.out(base))
        nil
      end
    end
  end
end
