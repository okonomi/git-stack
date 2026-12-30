# frozen_string_literal: true

module GitStack
  # One replay of stacks onto their parents, and what stays fixed while it runs.
  #
  # `topology` stays valid throughout, as nothing here creates or deletes refs and a
  # healed orphan roots its own subtree. A caller that rewrites the stack first must
  # load it again and build a new restacker.
  #
  # `held` maps a branch to the other worktree holding it (see
  # `other_worktree_checkouts`). `onto` maps a trunk to the upstream its children
  # restack onto (see `trunk_onto_refs`); it is empty unless `stack.trunkUpstream`
  # is on. `home` is the branch the command was run from, or "".
  #
  # `verb` is the command messages name, passed rather than derived from
  # `heal_orphans`: `drop` heals nothing but must send the user to `restack`.
  class StackRestacker
    def initialize(trunks, topology, held, onto, home, heal_orphans, verb)
      @trunks = trunks
      @topology = topology
      @held = held
      @onto = onto
      @home = home
      @heal_orphans = heal_orphans
      @verb = verb
    end

    # Rebase every branch in `root`'s subtree onto its parent, parents first.
    #
    # An untracked branch is left alone, not rebased onto a trunk. With
    # `heal_orphans` (`sync`), a branch whose parent is gone is first reparented onto
    # the trunk its own history rests on -- per branch, since the wrong trunk would
    # drop the commits of the one it was built on.
    #
    # A branch another worktree holds is rewritten there. When that worktree cannot
    # take it, the branch is skipped with all its descendants -- replaying them onto
    # the stale parent would only have to be undone -- and the skipped names are
    # returned, packed, for the caller to report. The rest of the forest is still
    # restacked.
    def restack(root)
      skipped = ""
      # A Hash for `key?`, not a Set: see `climb_to_root`.
      blocked = {}
      @topology.order_branches(root).each do |branch|
        parent = @topology.parent_of(branch)

        if @heal_orphans && @topology.parent_missing?(branch)
          trunk = GitStack.containing_trunk(branch, @trunks)
          GitStack.info "'#{branch}': parent '#{parent}' no longer exists; reparenting onto trunk '#{trunk}'"
          GitStack.die("failed to reparent '#{branch}'") unless GitStack.set_parent(branch, trunk)
          parent = trunk
        end

        # Pre-order, so a parent's verdict is in before its children are reached.
        if blocked.key?(parent)
          GitStack.info "warning: skipping '#{branch}': its parent '#{parent}' was skipped"
          blocked[branch] = true
          skipped = "#{skipped}#{branch}\n"
          next
        end

        if !parent.empty? && @topology.branch?(parent)
          ref = GitStack.parent_ref(parent, @onto)
          behind, ahead = GitStack.ahead_behind(ref, branch)
          # `behind == 0` has nothing to move but is still re-anchored below, which
          # back-fills a missing base. Nothing moves either, so a busy worktree
          # holding it is no reason to skip.
          if behind > 0
            wt = GitStack.worktree_of(@held, branch)
            busy = wt.empty? ? "" : GitStack.worktree_busy_reason(wt)
            unless busy.empty?
              GitStack.info "warning: skipping '#{branch}': its worktree '#{wt}' #{busy}"
              blocked[branch] = true
              skipped = "#{skipped}#{branch}\n"
              next
            end

            if ahead == 0
              # No commits of its own: fast-forward, since `--onto` would re-apply the
              # parent's work and conflict.
              GitStack.fast_forward!(branch, ref, wt)
            else
              GitStack.replay_onto!(branch, ref, @verb, wt, @home)
            end
          end
          # Every path above ends on the parent's tip, skips, or dies.
          GitStack.record_tip_base(branch, ref)
        end
      end
      skipped
    end

    # Dies, before anything has moved, when this worktree has uncommitted changes and
    # replaying `roots` would rebase a branch in it. git would refuse the rebase
    # anyway, but only once earlier branches had moved. `rebase.autoStash` is no way
    # through: it pops the changes on whichever branch is replayed first.
    #
    # A branch another worktree holds is replayed there and has its own check (see
    # `worktree_busy_reason`). `new_parent` is the parent `drop` is about to give the
    # roots, or "".
    def refuse_uncommitted!(roots, new_parent)
      # Submodules are ignored, as `git rebase` ignores them.
      return nil if GitStack.git_out("--no-optional-locks status --porcelain --untracked-files=no --ignore-submodules").empty?

      roots.each do |root|
        # A Hash for `key?`, not a Set: see `climb_to_root`.
        moving = {}
        @topology.order_branches(root).each do |branch|
          parent = @topology.parent_of(branch)
          parent = new_parent if branch == root && !new_parent.empty?
          parent = GitStack.containing_trunk(branch, @trunks) if @heal_orphans && @topology.parent_missing?(branch)
          next if parent.empty? || !@topology.branch?(parent)
          next unless moving.key?(parent) || GitStack.ahead_behind(GitStack.parent_ref(parent, @onto), branch)[0] > 0

          moving[branch] = true
          next unless GitStack.worktree_of(@held, branch).empty?

          GitStack.die("this worktree has uncommitted changes, and '#{@verb}' would rebase '#{branch}' in it.\n" \
              "Commit or stash them, then re-run '#{PROG} #{@verb}'. No branch has been rebased.")
        end
      end
      nil
    end
  end
end
