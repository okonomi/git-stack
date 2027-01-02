# frozen_string_literal: true

module GitStack
  module Stack
    # What git-stack records about one branch, as `branch.<name>.stack*` in git config.
    #
    # What only needs the name takes the name; what reads or writes the settings takes one
    # of these. Comparing it with a name, or looking it up among names, is silently false.
    #
    # Made from a name, and never kept in an Array or a Hash: those widen to untyped under
    # Spinel. So lists of branches, `Topology`'s too, hold names.
    #
    # Answers with what is recorded now, where `Topology` has the parents as of when it
    # was loaded.
    class Branch
      # Whether git-stack keeps a stack in step with its pull requests on GitHub
      # (`github`) or leaves the remote to the user (`local`). Recorded on every branch
      # of the stack, so deleting a merged root does not drop the rest back to local.
      SYNC_MODES = %w[local github].freeze

      attr_reader :name

      class << self
        # branch -> recorded parent, for every branch that has one.
        def parents = Settings.by_branch("stackParent")
      end

      def initialize(name)
        # `|| ""` keeps it a `String` under Spinel, rather than a `String?` that spreads to
        # whatever is given the name.
        @name = name || ""
      end

      def parent
        Settings.value_of("branch.#{@name}.stackParent")
      end

      def set_parent(parent)
        Settings.set("branch.#{@name}.stackParent", parent)
      end

      # The parent `parent`/`down` answer with: a trunk is its own, and a branch that
      # records none has the trunk its history rests on.
      def effective_parent(trunks)
        return @name if trunks.member?(@name)

        parent.empty? ? trunks.containing(@name) : parent
      end

      # The recorded stack base, or "".
      def base
        Settings.value_of("branch.#{@name}.stackBase")
      end

      # `base`, asked of git now. For a rebase about to start: another worktree's
      # restack may have moved the branch since the settings were read, and the old base
      # would replay the wrong commits.
      def base_now
        Settings.value_now("branch.#{@name}.stackBase")
      end

      def set_base(sha)
        Settings.set("branch.#{@name}.stackBase", sha)
      end

      # Set the parent and the base together. The old base goes first: cut off partway,
      # the branch then lacks only a base, which `Restacker` can do without, where the
      # base of one parent under the other drops commits from the next replay.
      def reparent!(parent)
        clear_base
        set_parent(parent)
        record_reparent_base(parent)
        nil
      end

      # Set a new parent because the old one leaves the stack unmerged, and its commits
      # become this branch's. They begin at `start`, the base recorded for the old one, or
      # "" when there is none to go by. The merge-base with `parent` may lie lower, when
      # `parent` was amended since, and would bring its old commits along.
      def take_over!(start, parent)
        if start.empty? || !Git::Commits.ancestor?(Git::Rev.new(start), Git::Rev.branch(@name))
          reparent!(parent)
          return
        end
        # In this order for the reason `reparent!` gives.
        clear_base
        set_parent(parent)
        set_base(start)
        nil
      end

      # Set a new parent because the old one, `merged`, has landed. The base stays: moved
      # to the merge-base, it would replay the landed commits.
      def reparent_past!(merged, parent)
        set_parent(parent)
        record_tip_base(Git::Rev.branch(merged)) if base.empty?
        nil
      end

      # The anchor the branch's stack belongs to, or "".
      def anchor
        Settings.value_of("branch.#{@name}.stackAnchor")
      end

      def set_anchor(anchor)
        Settings.set("branch.#{@name}.stackAnchor", anchor)
      end

      def clear_anchor
        Settings.unset("branch.#{@name}.stackAnchor")
      end

      # For an anchor: tells "every stack here was deleted" from "no stack yet".
      def mark_anchor_used
        Settings.set("branch.#{@name}.stackAnchorUsed", "true")
      end

      def anchor_used?
        Settings.boolean_of("branch.#{@name}.stackAnchorUsed") == "true"
      end

      # A value that is neither mode raises rather than reading as local, which would
      # quietly stop syncing a stack meant for GitHub.
      def sync_mode
        key = "branch.#{@name}.stackSync"
        value = Settings.value_of(key)
        if value.empty?
          key = "stack.defaultSync"
          value = Settings.value_of(key)
        end
        return "local" if value.empty?

        raise Error, "#{key} must be local or github, not '#{value}'" unless SYNC_MODES.include?(value)

        value
      end

      def github? = sync_mode == "github"

      # The mode recorded on the branch itself, or "", for handing it on to another:
      # `sync_mode`'s default, once recorded, would no longer follow
      # `stack.defaultSync`.
      def own_sync_mode
        Settings.value_of("branch.#{@name}.stackSync")
      end

      def set_sync_mode(mode)
        Settings.set("branch.#{@name}.stackSync", mode)
      end

      def clear_sync_mode
        Settings.unset("branch.#{@name}.stackSync")
      end

      # The SHA git-stack last pushed the branch at, or "".
      def pushed
        Settings.value_of("branch.#{@name}.stackPushed")
      end

      def set_pushed(sha)
        Settings.set("branch.#{@name}.stackPushed", sha)
      end

      # Whether `variable`, such as `stackAnchor`, already has this value, "" being none.
      def recorded?(variable, value) = Settings.recorded?("branch.#{@name}.#{variable}", value)

      # The parent last: cut off before that, the branch is still in the stack, and the
      # same command finishes the job.
      def untrack!
        clear_base
        clear_anchor
        clear_sync_mode
        clear_parent
        nil
      end

      # Delete the branch itself. Returns "" or git's reason.
      def delete_ref
        err = Git::Branches.force_delete(@name)
        # Its settings went with it.
        Settings.forget
        err
      end

      private

      # The base for a branch sitting exactly on the tip of `onto`.
      def record_tip_base(onto)
        set_base(Git::Commits.sha_of(onto))
        nil
      end

      def clear_parent
        Settings.unset("branch.#{@name}.stackParent")
      end

      def clear_base
        Settings.unset("branch.#{@name}.stackBase")
      end

      # The merge-base, not the parent's tip, since the branch may already have
      # diverged.
      def record_reparent_base(parent)
        base = Git::Commits.merge_base(Git::Rev.branch(@name), Git::Rev.branch(parent))
        if base.empty?
          Output.warning "no common ancestor of '#{@name}' and '#{parent}'; stack base not recorded"
          return
        end
        set_base(base)
        nil
      end
    end
  end
end
