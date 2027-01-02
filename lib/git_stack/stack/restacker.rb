# frozen_string_literal: true

module GitStack
  module Stack
    # One replay of the stacks at `roots` onto their parents. A caller that rewrites the
    # stack first must reload the workspace and build a new one.
    #
    # `verb` is the command messages name. It does not follow from `heal_orphans`:
    # `drop` heals nothing but must send the user to `restack`.
    class Restacker
      class << self
        # Raises if `restack` skipped anything: a partial restack must not read as success
        # to a script.
        def refuse_skipped!(skipped, verb)
          return if skipped.empty?

          raise Error, "#{verb} skipped #{skipped.length} branch(es): #{skipped.join(", ")}\n" \
                       "Deal with the branches warned about above, then re-run '#{PROG} #{verb}'."
        end
      end

      def initialize(workspace, roots, heal_orphans:, verb:)
        @topology = workspace.topology
        @worktrees = workspace.worktrees
        @trunk_refs = workspace.trunk_refs
        @home = workspace.home
        @heal_orphans = heal_orphans
        @verb = verb
        @maintained = false
        @stopped = false
        refs = parent_refs(roots)
        # Where every branch stands, as of now; `restack` itself moves some of them.
        @distances = Git::Distances.load(refs.keys, refs)
        @tips = Git::Branches.tips(refs.values.uniq)
      end

      # Rebase every branch in `root`'s subtree onto its parent, parents first. Returns
      # the branches skipped because their worktree cannot take a rebase, with their
      # descendants: replaying those onto a stale parent would only have to be undone.
      #
      # With `heal_orphans`, a branch whose parent is gone goes onto the trunk its own
      # history rests on. Another trunk would drop commits it was built on.
      #
      # On an error HEAD goes back to where the user was, unless a rebase is left stopped
      # for them.
      def restack(root)
        replay_stack(root)
      rescue Error => e
        Git::Head.move_to(@home) unless @stopped || @home.empty?
        raise e
      end

      # Raises, before anything has moved, if replaying `roots` would rebase a branch in
      # this worktree while it has uncommitted changes. git would refuse too, but only
      # once earlier branches had moved; and `rebase.autoStash` pops the changes on
      # whichever branch is replayed first.
      #
      # `new_parent` is the parent `drop` is about to give the roots, or "".
      def refuse_uncommitted!(roots, new_parent)
        return unless Git::Worktree.new("").uncommitted?

        roots.each do |root|
          # A Hash, not a Set, as in `replay_stack`.
          moving = {}
          @topology.order_branches(root).each do |branch|
            parent = @topology.parent_of(branch)
            parent = new_parent if branch == root && !new_parent.empty?
            parent = @topology.trunks.containing(branch) if @heal_orphans && @topology.parent_missing?(branch)
            next if parent.empty? || !@topology.branch?(parent)
            next unless moving.key?(parent) || behind?(branch, parent)

            moving[branch] = true
            next if @worktrees.holder_of(branch).found?

            raise Error, "this worktree has uncommitted changes, and '#{@verb}' would rebase '#{branch}' in it.\n" \
                         "Commit or stash them, then re-run '#{PROG} #{@verb}'. No branch has been rebased."
          end
        end
        nil
      end

      private

      def replay_stack(root)
        # A Hash, not a Set: Spinel's Set scans an Array on every `include?`.
        skipped = {}
        # The branches this has dealt with: they may have moved since they were measured,
        # so their children are measured again.
        handled = {}
        @topology.order_branches(root).each do |branch|
          parent = @heal_orphans && @topology.parent_missing?(branch) ? heal!(branch) : @topology.parent_of(branch)

          # Pre-order, so a parent's verdict is in before its children are reached.
          if skipped.key?(parent)
            Output.warning "skipping '#{branch}': its parent '#{parent}' was skipped"
            skipped[branch] = true
            next
          end

          next if parent.empty? || !@topology.branch?(parent)

          ref = @trunk_refs.ref_of(parent)
          if in_place?(branch, ref) && !handled.key?(parent)
            Branch.new(branch).set_base(@tips[ref] || "")
            next
          end

          handled[branch] = true
          tip = catch_up!(branch, ref)
          if tip.empty?
            skipped[branch] = true
          else
            # Also for a branch that did not move, which back-fills a missing base.
            Branch.new(branch).set_base(tip)
          end
        end
        skipped.keys
      end

      # branch -> its parent's ref. Apart from `initialize` because a `{}` filled and passed
      # on in one body widens to untyped under Spinel.
      def parent_refs(roots)
        refs = {}
        roots.each do |root|
          @topology.order_branches(root).each do |branch|
            parent = @topology.parent_of(branch)
            refs[branch] = @trunk_refs.ref_of(parent) if @topology.branch?(branch) && @topology.branch?(parent)
          end
        end
        refs
      end

      # Whether `branch` was on the tip of `ref`, its parent, when measured.
      def in_place?(branch, ref)
        @distances.measured?(branch) && @tips.key?(ref) && @distances.between(ref, branch).behind == 0
      end

      # `parent` need not be the recorded one.
      def behind?(branch, parent) = @distances.between(@trunk_refs.ref_of(parent), branch).behind > 0

      # Put an orphan on a trunk, and return that trunk.
      def heal!(branch)
        trunk = @topology.trunks.containing(branch)
        Output.info "'#{branch}': parent '#{@topology.parent_of(branch)}' no longer exists; reparenting onto trunk '#{trunk}'"
        Branch.new(branch).set_parent(trunk)
        trunk
      end

      # Bring `branch` onto the tip of `ref`, and return that commit. "", with nothing
      # moved, if the worktree holding it cannot take a rebase.
      def catch_up!(branch, ref)
        # git before 2.41 measured nothing, and a check costs it several questions. A
        # branch that is up to date needs none.
        return Git::Commits.sha_of(ref) if @distances.unmeasured? && Git::Distance.between(ref, branch).behind == 0

        base = Branch.new(branch).base_now
        check = Git::RebaseCheck.load(branch, ref, base)
        return check.tip if check.behind == 0

        worktree = @worktrees.holder_of(branch)
        busy = worktree.found? ? worktree.busy_reason : ""
        unless busy.empty?
          Output.warning "skipping '#{branch}': its worktree '#{worktree.path}' #{busy}"
          return ""
        end

        if check.ahead == 0
          # No commits of its own: fast-forward, since `--onto` would re-apply the
          # parent's work and conflict.
          fast_forward!(branch, ref, worktree)
        else
          replay_onto!(branch, ref, worktree, base, check)
        end
        check.tip
      end

      # `onto` is the parent's full ref, `worktree` what `Git::Worktrees` has for `branch`,
      # and `recorded` its stack base, which `check` was asked about.
      def replay_onto!(branch, onto, worktree, recorded, check)
        parent = Git::Branches.label(onto)
        Output.info "restacking #{Color.cyan(branch)} onto #{Color.cyan(parent)}#{worktree.suffix}"
        base = resolve_stack_base(branch, onto, recorded, check)
        rebase = Git::Rebase.new(branch, worktree)
        # Maintenance once is enough for a whole stack.
        err = rebase.replay(onto, base, maintain: !@maintained)
        @maintained = true
        return if err.empty?

        conflicted = rebase.conflicted?
        if conflicted && !worktree.found?
          # Left stopped: the graph is worked out afresh on every run, so once the user
          # continues the rebase, the same command picks up from there.
          @stopped = true
          back = @home.empty? || @home == branch ? "" : "git checkout #{@home} && "
          raise Error, "conflict while rebasing '#{branch}' onto '#{parent}'; the rebase is stopped there.\n" \
                       "Resolve the files 'git status' lists and 'git add' them, then:\n" \
                       "    git rebase --continue\n" \
                       "    #{back}#{PROG} #{@verb}\n" \
                       "Or put '#{branch}' back with 'git rebase --abort'."
        end

        rebase.abort!
        unless conflicted
          raise Error, "could not rebase '#{branch}' onto '#{parent}'#{worktree.suffix}; it is where it was. #{Git.says(err)}\n" \
                       "Deal with that, then re-run '#{PROG} #{@verb}'."
        end
        # Not left stopped in another worktree: whoever works there did not ask for it.
        recover = base.empty? ? "git rebase #{parent}" : "git rebase --onto #{parent} #{base}"
        raise Error, "conflict while rebasing '#{branch}' onto '#{parent}'#{worktree.suffix}.\n" \
                     "Resolve it manually with:\n" \
                     "    cd #{Git.sh(worktree.path)} && #{recover}\n" \
                     "then re-run '#{PROG} #{@verb}'."
      end

      # The base for `git rebase --onto`, or "" for a plain rebase.
      #
      # The recorded one is kept only while it is in `branch`'s history and not in the
      # parent's -- the squash-merged-parent case `--onto` exists for. In the parent's,
      # as after a manual rebase, some commits above it are already there and would
      # conflict.
      #
      # "" and not the merge-base, which would turn off git's patch-id skip: the old
      # copies of a parent rebased outside git-stack would be re-applied and conflict.
      def resolve_stack_base(branch, onto, base, check)
        if base.empty?
          Output.info "'#{branch}': no recorded stack base; rebasing onto '#{Git::Branches.label(onto)}'"
          return ""
        end
        unless check.base_in_branch?
          Output.info "'#{branch}': stack base #{base} is not in its history; rebasing onto '#{Git::Branches.label(onto)}'"
          return ""
        end

        check.base_in_onto? ? "" : base
      end

      # Move `branch`, which has no commits of its own, up to `parent`'s tip.
      def fast_forward!(branch, onto, worktree)
        parent = Git::Branches.label(onto)
        Output.info "fast-forwarding #{Color.cyan(branch)} to #{Color.cyan(parent)}#{worktree.suffix}"
        err = worktree.found? ? "" : Git::Head.move_to(branch)
        err = worktree.fast_forward(onto) if err.empty?
        raise Error, "failed to fast-forward '#{branch}' to '#{parent}'#{worktree.suffix}. #{Git.says(err)}" unless err.empty?

        nil
      end
    end
  end
end
