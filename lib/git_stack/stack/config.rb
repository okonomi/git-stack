# frozen_string_literal: true

module GitStack
  module Stack
    # What git-stack records about one branch, as `branch.<name>.stack*` in git config.
    #
    # Methods that take a name, not an object for a branch: a list of such objects
    # widens to untyped under Spinel (#66).
    class Config
      # Whether git-stack keeps a stack in step with its pull requests on GitHub
      # (`github`) or leaves the remote to the user (`local`). Recorded on every branch
      # of the stack, so deleting a merged root does not drop the rest back to local.
      SYNC_MODES = %w[local github].freeze

      class << self
        def parent_of(branch)
          Git.out("config --get branch.#{Git.sh(branch)}.stackParent")
        end

        def set_parent(branch, parent)
          Git::Config.set("branch.#{branch}.stackParent", parent)
        end

        # In one scan, so traversals need no `git` per node.
        def scan_parents
          Git.out("config --get-regexp '^branch\\..*\\.stackparent$'")
        end

        # The parent `parent`/`down` answer with: a trunk is its own, and a branch that
        # records none has the trunk its history rests on.
        def effective_parent(branch, trunks)
          return branch if trunks.member?(branch)

          parent = parent_of(branch)
          parent.empty? ? trunks.containing(branch) : parent
        end

        # The recorded stack base, or "".
        def base_of(branch)
          Git.out("config --get branch.#{Git.sh(branch)}.stackBase")
        end

        def set_base(branch, sha)
          Git::Config.set("branch.#{branch}.stackBase", sha)
        end

        # The base for a branch sitting exactly on the tip of `onto`, a full ref.
        def record_tip_base(branch, onto)
          set_base(branch, Git.out("rev-parse #{Git.sh(onto)}"))
          nil
        end

        # Set the parent and the base together: a base left over from the old parent
        # replays the wrong range. Parent first, so that a newly tracked branch cut off
        # between the two lacks only its base, which `Restacker` can do without.
        def reparent!(branch, parent, err)
          Output.die(err) unless set_parent(branch, parent)
          record_reparent_base(branch, parent)
          nil
        end

        # Give `child` a new parent because its old one, `merged`, has landed. The base
        # stays: moved to the merge-base, it would replay the landed commits.
        def reparent_past!(child, merged, parent)
          Output.die("failed to reparent '#{child}' onto '#{parent}'") unless set_parent(child, parent)
          record_tip_base(child, "refs/heads/#{merged}") if base_of(child).empty?
          nil
        end

        # The anchor `branch`'s stack belongs to, or "".
        def anchor_of(branch)
          Git.out("config --get branch.#{Git.sh(branch)}.stackAnchor")
        end

        def set_anchor(branch, anchor)
          Git::Config.set("branch.#{branch}.stackAnchor", anchor)
        end

        def clear_anchor(branch)
          Git::Config.unset("branch.#{branch}.stackAnchor")
        end

        # Tells "every stack here was deleted" from "no stack yet".
        def mark_anchor_used(anchor)
          Git::Config.set("branch.#{anchor}.stackAnchorUsed", "true")
        end

        def anchor_used?(anchor)
          Git.out("config --type=bool --get branch.#{Git.sh(anchor)}.stackAnchorUsed") == "true"
        end

        # A value that is neither mode dies rather than reading as local, which would
        # quietly stop syncing a stack meant for GitHub.
        def sync_mode_of(branch)
          key = "branch.#{branch}.stackSync"
          value = Git.out("config --get #{Git.sh(key)}")
          if value.empty?
            key = "stack.defaultSync"
            value = Git.out("config --get stack.defaultSync")
          end
          return "local" if value.empty?

          Output.die("#{key} must be local or github, not '#{value}'") unless SYNC_MODES.include?(value)
          value
        end

        def github?(branch) = sync_mode_of(branch) == "github"

        # The mode recorded on `branch` itself, or "", for handing it on to another
        # branch: `sync_mode_of`'s default, once recorded, would no longer follow
        # `stack.defaultSync`.
        def own_sync_mode_of(branch)
          Git.out("config --get branch.#{Git.sh(branch)}.stackSync")
        end

        def set_sync_mode(branch, mode)
          Git::Config.set("branch.#{branch}.stackSync", mode)
        end

        # The SHA git-stack last pushed `branch` at, or "".
        def pushed_of(branch)
          Git.out("config --get branch.#{Git.sh(branch)}.stackPushed")
        end

        def set_pushed(branch, sha)
          Git::Config.set("branch.#{branch}.stackPushed", sha)
        end

        def untrack!(branch)
          clear_parent(branch)
          clear_base(branch)
          clear_anchor(branch)
          Git::Config.unset("branch.#{branch}.stackSync")
          nil
        end

        private

        def clear_parent(branch)
          Git::Config.unset("branch.#{branch}.stackParent")
        end

        def clear_base(branch)
          Git::Config.unset("branch.#{branch}.stackBase")
        end

        # The merge-base, not the parent's tip, since the branch may already have
        # diverged.
        def record_reparent_base(branch, parent)
          base = Git.out("merge-base #{Git::Branches.ref(branch)} #{Git::Branches.ref(parent)}")
          if base.empty?
            Output.info "warning: no common ancestor of '#{branch}' and '#{parent}'; stack base not recorded"
            return
          end
          set_base(branch, base)
          nil
        end
      end
    end
  end
end
