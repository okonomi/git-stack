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
        # Dies if `restack` skipped anything: a partial restack must not read as success
        # to a script.
        def report_skipped!(skipped, verb)
          return if skipped.empty?

          Output.die("#{verb} skipped #{skipped.length} branch(es): #{skipped.join(", ")}\n" \
                     "Deal with the branches warned about above, then re-run '#{PROG} #{verb}'.")
          nil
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
        refs = parent_refs(roots)
        # Where every branch stands, as of now; `restack` itself moves some of them.
        @counts = Git::AheadBehind.batch(refs.keys, refs)
        @tips = Git::Branches.tips(refs.values.uniq)
      end

      # Rebase every branch in `root`'s subtree onto its parent, parents first. Returns
      # the branches skipped because their worktree cannot take a rebase, with their
      # descendants: replaying those onto a stale parent would only have to be undone.
      #
      # With `heal_orphans`, a branch whose parent is gone goes onto the trunk its own
      # history rests on. Another trunk would drop commits it was built on.
      def restack(root)
        # A Hash, not a Set: Spinel's Set scans an Array on every `include?`.
        skipped = {}
        # The branches this has dealt with: they may have moved since they were measured,
        # so their children are measured again.
        handled = {}
        @topology.order_branches(root).each do |branch|
          parent = @heal_orphans && @topology.parent_missing?(branch) ? heal!(branch) : @topology.parent_of(branch)

          # Pre-order, so a parent's verdict is in before its children are reached.
          if skipped.key?(parent)
            Output.info "warning: skipping '#{branch}': its parent '#{parent}' was skipped"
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

      # Dies, before anything has moved, if replaying `roots` would rebase a branch in
      # this worktree while it has uncommitted changes. git would refuse too, but only
      # once earlier branches had moved; and `rebase.autoStash` pops the changes on
      # whichever branch is replayed first.
      #
      # `new_parent` is the parent `drop` is about to give the roots, or "".
      def refuse_uncommitted!(roots, new_parent)
        # Submodules are ignored, as `git rebase` ignores them.
        return if Git.out("--no-optional-locks status --porcelain --untracked-files=no --ignore-submodules").empty?

        roots.each do |root|
          # A Hash, not a Set, as in `restack`.
          moving = {}
          @topology.order_branches(root).each do |branch|
            parent = @topology.parent_of(branch)
            parent = new_parent if branch == root && !new_parent.empty?
            parent = @topology.trunks.containing(branch) if @heal_orphans && @topology.parent_missing?(branch)
            next if parent.empty? || !@topology.branch?(parent)
            next unless moving.key?(parent) || behind?(branch, parent)

            moving[branch] = true
            next unless @worktrees.holder_of(branch).empty?

            Output.die("this worktree has uncommitted changes, and '#{@verb}' would rebase '#{branch}' in it.\n" \
                       "Commit or stash them, then re-run '#{PROG} #{@verb}'. No branch has been rebased.")
          end
        end
        nil
      end

      private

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
        @counts.key?(branch) && @tips.key?(ref) && Git::AheadBehind.within(@counts, ref, branch)[0] == 0
      end

      # `parent` need not be the recorded one, which `@counts` is measured against.
      def behind?(branch, parent)
        ref = @trunk_refs.ref_of(parent)
        counts = parent == @topology.parent_of(branch) ? Git::AheadBehind.within(@counts, ref, branch) : Git::AheadBehind.of(ref, branch)
        counts[0] > 0
      end

      # Put an orphan on a trunk, and return that trunk.
      def heal!(branch)
        trunk = @topology.trunks.containing(branch)
        Output.info "'#{branch}': parent '#{@topology.parent_of(branch)}' no longer exists; reparenting onto trunk '#{trunk}'"
        Output.die("failed to reparent '#{branch}'") unless Branch.new(branch).set_parent(trunk)
        trunk
      end

      # Bring `branch` onto the tip of `ref`, and return that commit. "", with nothing
      # moved, if the worktree holding it cannot take a rebase.
      def catch_up!(branch, ref)
        # git before 2.41 measured nothing, and a check costs it several questions. A
        # branch that is up to date needs none.
        return Git.out("rev-parse #{Git.sh(ref)}") if @counts.empty? && Git::AheadBehind.of(ref, branch)[0] == 0

        base = Branch.new(branch).base_now
        check = Git::RebaseCheck.load(branch, ref, base)
        return check.tip if check.behind == 0

        wt = @worktrees.holder_of(branch)
        busy = wt.empty? ? "" : Git::Worktrees.busy_reason(wt)
        unless busy.empty?
          Output.info "warning: skipping '#{branch}': its worktree '#{wt}' #{busy}"
          return ""
        end

        if check.ahead == 0
          # No commits of its own: fast-forward, since `--onto` would re-apply the
          # parent's work and conflict.
          fast_forward!(branch, ref, wt)
        else
          replay_onto!(branch, ref, wt, base, check)
        end
        check.tip
      end

      # `onto` is the parent's full ref, `wt` the other worktree holding `branch`, or "",
      # and `recorded` its stack base, which `check` was asked about.
      def replay_onto!(branch, onto, wt, recorded, check)
        parent = Git::Branches.label(onto)
        Output.info "restacking #{Color.cyan(branch)} onto #{Color.cyan(parent)}#{Git::Worktrees.suffix(wt)}"
        base = resolve_stack_base(branch, onto, recorded, check)
        at = Git::Worktrees.at(wt)
        # The rev is qualified; the trailing branch stays bare because git checks it out
        # (see `Git::Branches.ref`). In another worktree it is already checked out, and
        # naming it is what git refuses.
        target = wt.empty? ? " #{Git.sh(branch)}" : ""
        rebase = "#{at}#{without_maintenance}rebase --quiet"
        err = if base.empty?
                Git.error("#{rebase} #{Git.sh(onto)}#{target}")
              else
                Git.error("#{rebase} --onto #{Git.sh(onto)} #{Git.sh(base)}#{target}")
              end
        return if err.empty?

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

      # The option that keeps a rebase from starting git's automatic maintenance, or ""
      # for the first one: once is enough for a whole stack.
      #
      # Not a `git maintenance run --auto` of our own at the end, which would run even
      # where the user has turned `maintenance.auto` off.
      def without_maintenance
        return "-c maintenance.auto=false " if @maintained

        @maintained = true
        ""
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
      def fast_forward!(branch, onto, wt)
        parent = Git::Branches.label(onto)
        Output.info "fast-forwarding #{Color.cyan(branch)} to #{Color.cyan(parent)}#{Git::Worktrees.suffix(wt)}"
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
