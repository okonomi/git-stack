# frozen_string_literal: true

module GitStack
  # `sync` for one github stack: take in what GitHub did instead of restacking
  # (ADR 0001 D5), since GitHub rebases the stack itself when its bottom merges,
  # and a local restack on top would only fight it.
  #
  # `worktrees`, `trunk_refs` and `home` are as in `StackRestacker`.
  class GithubIntake
    def initialize(root, trunks, topology, worktrees, trunk_refs, home)
      @root = root
      @trunks = trunks
      @topology = topology
      @worktrees = worktrees
      @trunk_refs = trunk_refs
      @home = home
      @remote = GitStack.push_remote_for(root)
      @owner = ""
      @skipped = ""
      # Skipped branch -> why. A Hash for `key?`, not a Set: see `climb_to_root`. The
      # reason rather than `true`, which widens a Hash held in a field to untyped.
      @blocked = {}
      # A dropped branch -> the parent its children now have.
      @moved_to = {}
    end

    # Returns the skipped branches, packed, for `report_skipped!`. `fetched` is the
    # run's fetch record (see `fetch_once`).
    def take_in!(fetched)
      unless !@remote.empty? && GitStack.fetch_once(@remote, fetched)
        GitStack.info "warning: skipping github stack '#{@root}': fetching its remote failed"
        return GitStack.pack_lines(@topology.order_branches(@root))
      end
      @owner = GitStack.gh_api("#{GH_REPO} --jq .owner.login")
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

      GitStack.set_parent(branch, parent) if parent != @topology.parent_of(branch)

      pr = GitStack.gh_last_pr(@owner, branch)
      return leave_stack!(branch, parent, GitStack.tab_head(pr)) unless GitStack.tab_field(pr, 2).empty?

      tip = GitStack.git_out("rev-parse --verify --quiet #{GitStack.sh("refs/remotes/#{@remote}/#{branch}")}")
      if tip.empty?
        GitStack.info "warning: '#{@remote}/#{branch}' does not exist; leaving '#{branch}' as it is"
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
      parent = GitStack.containing_trunk(branch, @trunks) if !@topology.trunk?(parent) && !@topology.branch?(parent)
      # `to_s` here and in `leave_stack!`: without them `parent` and `@moved_to` widen
      # each other to untyped.
      parent = @moved_to[parent].to_s while @moved_to.key?(parent)
      parent
    end

    # Leave `branch` as it is, and with it the branches above, as `restack` does for a
    # busy worktree.
    def skip!(branch, why)
      GitStack.info "warning: skipping '#{branch}': #{why}"
      @blocked[branch] = why
      @skipped = "#{@skipped}#{branch}\n"
      nil
    end

    # As `drop` would for a merged branch: its children reconnect to its parent. Its
    # ref is kept.
    def leave_stack!(branch, parent, number)
      GitStack.untrack!(branch)
      @moved_to[branch] = parent.to_s
      @topology.children_of(branch).each { |child| GitStack.set_parent(child, parent) }
      GitStack.info "'#{branch}': ##{number} merged; dropped it from the stack (the branch is kept; 'git branch -D #{branch}' removes it)"
      nil
    end

    # Move `branch` to `tip`, its remote tip, and return "" or why it could not.
    def follow_remote!(branch, tip)
      local = GitStack.git_out("rev-parse #{GitStack.branch_ref(branch)}")
      return "" if local == tip

      # Safe to move only when nothing local would be lost: what git-stack last
      # pushed, or something the remote tip already contains.
      unless local == GitStack.get_pushed(branch) ||
             GitStack.git_ok("merge-base --is-ancestor #{GitStack.sh(local)} #{GitStack.sh(tip)}")
        return "it has commits not on '#{@remote}/#{branch}'; " \
               "run '#{PROG} submit' to push them, or reset it to '#{@remote}/#{branch}'"
      end
      why = move_ref!(branch, tip, local)
      GitStack.info "'#{branch}': took in #{GitStack.cyan("#{@remote}/#{branch}")} as GitHub left it" if why.empty?
      why
    end

    # Move `branch` from `old` to `sha`, where it is checked out if it is, and
    # return "" or why it could not. `reset --keep` there, not `--hard`: it refuses
    # rather than discards a local change the move would touch.
    def move_ref!(branch, sha, old)
      wt = branch == @home ? GitStack.git_out("rev-parse --show-toplevel") : @worktrees.holder_of(branch)
      if wt.empty?
        return "" if GitStack.git_ok("update-ref #{GitStack.sh("refs/heads/#{branch}")} #{GitStack.sh(sha)} #{GitStack.sh(old)}")

        return "its ref moved while this ran"
      end
      busy = GitStack.worktree_busy_reason(wt)
      return "its worktree '#{wt}' #{busy}" unless busy.empty?

      err = GitStack.git_error("#{GitStack.worktree_at(wt)}reset --quiet --keep #{GitStack.sh(sha)}")
      err.empty? ? "" : "resetting it in '#{wt}' failed. #{GitStack.git_says(err)}"
    end

    # Re-record the base and the pushed SHA on the remote tip, or the next restack
    # would replay from a base GitHub's rebase left behind.
    def record_tip(branch, parent, tip)
      GitStack.git_config_write("branch.#{GitStack.sh(branch)}.stackPushed #{GitStack.sh(tip)}")
      ref = @trunk_refs.ref_of(parent)
      on_parent = GitStack.git_ok("merge-base --is-ancestor #{GitStack.sh(ref)} #{GitStack.sh(tip)}")
      base = on_parent ? "rev-parse #{GitStack.sh(ref)}" : "merge-base #{GitStack.sh(ref)} #{GitStack.sh(tip)}"
      GitStack.set_base(branch, GitStack.git_out(base))
      nil
    end
  end
end
