# frozen_string_literal: true

module GitStack
  module Stack
    # One replay of stacks onto their parents, and what stays fixed while it runs.
    #
    # The topology stays valid throughout, as nothing here creates or deletes refs and a
    # healed orphan roots its own subtree. A caller that rewrites the stack first must
    # reload the workspace and build a new restacker.
    #
    # `verb` is the command messages name, passed rather than derived from
    # `heal_orphans`: `drop` heals nothing but must send the user to `restack`.
    class Restacker
      # Dies listing the branches `Restacker#restack` skipped, if any, in place of
      # `done.`: a partial restack must not read as success to a script.
      def self.report_skipped!(skipped, verb)
        names = Rows.unpack(skipped)
        return nil if names.empty?

        Output.die("#{verb} skipped #{names.length} branch(es): #{names.join(", ")}\n" \
                   "Deal with the branches warned about above, then re-run '#{PROG} #{verb}'.")
        nil
      end

      def initialize(workspace, heal_orphans, verb)
        @topology = workspace.topology
        @worktrees = workspace.worktrees
        @trunk_refs = workspace.trunk_refs
        @home = workspace.home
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
            trunk = @topology.trunks.containing(branch)
            Output.info "'#{branch}': parent '#{parent}' no longer exists; reparenting onto trunk '#{trunk}'"
            Output.die("failed to reparent '#{branch}'") unless Config.set_parent(branch, trunk)
            parent = trunk
          end

          # Pre-order, so a parent's verdict is in before its children are reached.
          if blocked.key?(parent)
            Output.info "warning: skipping '#{branch}': its parent '#{parent}' was skipped"
            blocked[branch] = true
            skipped = "#{skipped}#{branch}\n"
            next
          end

          if !parent.empty? && @topology.branch?(parent)
            ref = @trunk_refs.ref_of(parent)
            behind, ahead = Git::AheadBehind.of(ref, branch)
            # `behind == 0` has nothing to move but is still re-anchored below, which
            # back-fills a missing base. Nothing moves either, so a busy worktree
            # holding it is no reason to skip.
            if behind > 0
              wt = @worktrees.holder_of(branch)
              busy = wt.empty? ? "" : Git::Worktrees.busy_reason(wt)
              unless busy.empty?
                Output.info "warning: skipping '#{branch}': its worktree '#{wt}' #{busy}"
                blocked[branch] = true
                skipped = "#{skipped}#{branch}\n"
                next
              end

              if ahead == 0
                # No commits of its own: fast-forward, since `--onto` would re-apply the
                # parent's work and conflict.
                fast_forward!(branch, ref, wt)
              else
                replay_onto!(branch, ref, wt)
              end
            end
            # Every path above ends on the parent's tip, skips, or dies.
            Config.record_tip_base(branch, ref)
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
      # `Git::Worktrees.busy_reason`). `new_parent` is the parent `drop` is about to
      # give the roots, or "".
      def refuse_uncommitted!(roots, new_parent)
        # Submodules are ignored, as `git rebase` ignores them.
        return nil if Git.out("--no-optional-locks status --porcelain --untracked-files=no --ignore-submodules").empty?

        roots.each do |root|
          # A Hash for `key?`, not a Set: see `climb_to_root`.
          moving = {}
          @topology.order_branches(root).each do |branch|
            parent = @topology.parent_of(branch)
            parent = new_parent if branch == root && !new_parent.empty?
            parent = @topology.trunks.containing(branch) if @heal_orphans && @topology.parent_missing?(branch)
            next if parent.empty? || !@topology.branch?(parent)
            next unless moving.key?(parent) || Git::AheadBehind.of(@trunk_refs.ref_of(parent), branch)[0] > 0

            moving[branch] = true
            next unless @worktrees.holder_of(branch).empty?

            Output.die("this worktree has uncommitted changes, and '#{@verb}' would rebase '#{branch}' in it.\n" \
                "Commit or stash them, then re-run '#{PROG} #{@verb}'. No branch has been rebased.")
          end
        end
        nil
      end

      private

      # Replay `branch`'s own commits onto `parent`, or die with the recovery command.
      # `wt` is the other worktree holding `branch`, or "". `onto` is the parent's full
      # ref (see `TrunkRefs#ref_of`).
      def replay_onto!(branch, onto, wt)
        parent = Git::Branches.label(onto)
        Output.info "restacking #{Output.cyan(branch)} onto #{Output.cyan(parent)}#{Git::Worktrees.suffix(wt)}"
        base = resolve_stack_base(branch, onto)
        at = Git::Worktrees.at(wt)
        # The rev is qualified; the trailing branch stays bare because git checks it out
        # (see `Git::Branches.ref`). In another worktree it is already checked out, and
        # naming it is what git refuses.
        target = wt.empty? ? " #{Git.sh(branch)}" : ""
        if base.empty?
          err = Git.error("#{at}rebase --quiet #{Git.sh(onto)}#{target}")
        else
          err = Git.error("#{at}rebase --quiet --onto #{Git.sh(onto)} #{Git.sh(base)}#{target}")
        end
        return nil if err.empty?

        # Read from the index, not from git's message, which is translated. Before any
        # abort, which clears it.
        conflicted = !Git.out("#{at}diff --name-only --diff-filter=U").empty?
        if conflicted && wt.empty?
          # Left stopped: the graph is worked out afresh on every run, so once the user
          # continues the rebase, the same command picks up from there.
          back = @home.empty? || @home == branch ? "" : "git checkout #{@home} && "
          Output.die("conflict while rebasing '#{branch}' onto '#{parent}'; the rebase is stopped there.\n" \
                     "Resolve the files 'git status' lists and 'git add' them, then:\n" \
                     "    git rebase --continue\n" \
                     "    #{back}#{PROG} #{@verb}\n" \
                     "Or put '#{branch}' back with 'git rebase --abort'.")
        end

        Git.ok?("#{at}rebase --abort")
        # The walk, and the abort, leave HEAD on a branch the user did not ask for.
        Git.ok?("checkout #{Git.sh(@home)}") unless @home.empty?
        unless conflicted
          Output.die("could not rebase '#{branch}' onto '#{parent}'#{Git::Worktrees.suffix(wt)}; it is where it was. #{Git.says(err)}\n" \
                     "Deal with that, then re-run '#{PROG} #{@verb}'.")
        end
        # Not left stopped in another worktree: whoever works there did not ask for it.
        recover = base.empty? ? "git rebase #{parent}" : "git rebase --onto #{parent} #{base}"
        Output.die("conflict while rebasing '#{branch}' onto '#{parent}'#{Git::Worktrees.suffix(wt)}.\n" \
                   "Resolve it manually with:\n" \
                   "    cd #{Git.sh(wt)} && #{recover}\n" \
                   "then re-run '#{PROG} #{@verb}'.")
        nil
      end

      # The base for `git rebase --onto <parent> <base> <branch>`, or "" to plain-rebase
      # onto `parent`.
      #
      # The recorded stackBase is kept only while it is a commit in `branch`'s history
      # above the merge-base -- the squash-merged-parent case `--onto` exists for. A
      # base below the merge-base is not used: after a manual rebase or pull, the
      # commits in between are already in `parent` and would conflict.
      #
      # "" stands in for the merge-base, because `--onto <parent> <merge-base>` makes
      # the merge-base the upstream and turns off git's patch-id skip: the old copies
      # of a parent rebased outside git-stack are then re-applied and conflict.
      #
      # `onto` is the parent's full ref (see `TrunkRefs#ref_of`).
      def resolve_stack_base(branch, onto)
        base = Config.base_of(branch)
        if base.empty?
          Output.info "'#{branch}': no recorded stack base; rebasing onto '#{Git::Branches.label(onto)}'"
          return ""
        end
        unless Git.ok?("rev-parse --verify --quiet #{Git.sh(base)}^{commit}") &&
               Git.ancestor?(Git.sh(base), Git::Branches.ref(branch))
          Output.info "'#{branch}': stack base #{base} is not in its history; rebasing onto '#{Git::Branches.label(onto)}'"
          return ""
        end
        mb = onto.empty? ? "" : Git.out("merge-base #{Git::Branches.ref(branch)} #{Git.sh(onto)}")
        return "" if !mb.empty? && Git.ancestor?(Git.sh(base), Git.sh(mb))
        base
      end

      # Move `branch`, which has no commits of its own, up to `parent`'s tip.
      def fast_forward!(branch, onto, wt)
        parent = Git::Branches.label(onto)
        Output.info "fast-forwarding #{Output.cyan(branch)} to #{Output.cyan(parent)}#{Git::Worktrees.suffix(wt)}"
        # `checkout` names a branch, `merge` takes a rev (see `Git::Branches.ref`).
        merge = "merge --ff-only #{Git.sh(onto)}"
        err = wt.empty? ? Git.error("checkout #{Git.sh(branch)}") : ""
        err = Git.error("#{Git::Worktrees.at(wt)}#{merge}") if err.empty?
        Output.die("failed to fast-forward '#{branch}' to '#{parent}'#{Git::Worktrees.suffix(wt)}. #{Git.says(err)}") unless err.empty?
        nil
      end
    end
  end
end
