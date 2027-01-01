# frozen_string_literal: true

module GitStack
  module Stack
    # What git-stack records about one branch, as `branch.<name>.stack*` in git config:
    # its parent, its base, its anchor, its sync-mode and the SHA last pushed; and on an
    # anchor, that it has been used.
    #
    # Functions on a name, not an object for a branch: a list of such objects widens to
    # untyped under Spinel (#66).
    class Config
      # A stack's sync-mode says whether git-stack also keeps it in step with a
      # GitHub stack of pull requests (`github`) or leaves the remote to the user
      # (`local`, the default). Recorded on every branch of the stack, as `stackAnchor`
      # is, so deleting a merged root does not drop the rest back to local.
      SYNC_MODES = %w[local github].freeze

      class << self
        def parent_of(branch)
          Git.out("config --get branch.#{Git.sh(branch)}.stackParent")
        end

        def set_parent(branch, parent)
          Git::Config.set("branch.#{branch}.stackParent", parent)
        end

        # Every `branch.<name>.stackParent` in one scan, so traversals read children in
        # memory rather than spawning `git` per node.
        def scan_parents
          Git.out("config --get-regexp '^branch\\..*\\.stackparent$'")
        end

        # The parent `parent`/`down` answer with: a trunk is its own (the bottom), a
        # recorded parent wins, and otherwise the trunk the branch's history rests on.
        # The only place that resolves a trunk for a parentless branch; a snapshot cannot
        # afford `Trunks#containing` per node (#73).
        #
        # One hop only. "Where does this stack start" is `Topology#climb_to_root`'s
        # question (#80).
        def effective_parent(branch, trunks)
          return branch if trunks.member?(branch)

          parent = parent_of(branch)
          parent.empty? ? trunks.containing(branch) : parent
        end

        # The recorded stack base, or "" when none is (a branch predating stackBase, or
        # unrelated histories at reparent time).
        def base_of(branch)
          Git.out("config --get branch.#{Git.sh(branch)}.stackBase")
        end

        def set_base(branch, sha)
          Git::Config.set("branch.#{branch}.stackBase", sha)
        end

        # The base for a branch sitting exactly on `onto`'s tip (after `create` or a
        # replay). `onto` is a full ref: the upstream a trunk child was replayed onto,
        # not the trunk it names as parent.
        def record_tip_base(branch, onto)
          set_base(branch, Git.out("rev-parse #{Git.sh(onto)}"))
          nil
        end

        # Set the parent and re-anchor the base together: a base left over from the old
        # parent replays the wrong range. `err` keeps each command's own wording.
        # `Restacker#restack` does not come through here; it anchors on the tip after
        # rebasing.
        #
        # Parent first, everywhere: config has no multi-key transaction, and a run cut
        # off between the two writes leaves a missing base, which `Restacker` recovers as a
        # merge-base. The other order would leave a base beside the old parent.
        def reparent!(branch, parent, err)
          Output.die(err) unless set_parent(branch, parent)
          record_reparent_base(branch, parent)
          nil
        end

        # Give `child` a new parent because its old one, `merged`, has landed. The base
        # stays: it marks where the child's own commits begin, and moving it to the
        # merge-base would replay the landed ones.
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

        # Kept on the anchor itself, so it tells "every stack here was deleted" from
        # "no stack yet", and goes with the anchor when that is deleted.
        def mark_anchor_used(anchor)
          Git::Config.set("branch.#{anchor}.stackAnchorUsed", "true")
        end

        # True once a stack was created on `anchor` (see `mark_anchor_used`).
        def anchor_used?(anchor)
          Git.out("config --type=bool --get branch.#{Git.sh(anchor)}.stackAnchorUsed") == "true"
        end

        # `branch`'s mode: its own `stackSync`, else `stack.defaultSync`, else local. A
        # value that is neither dies rather than reading as local, which would quietly
        # stop syncing a stack meant for GitHub.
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

        def set_sync_mode(branch, mode)
          Git::Config.set("branch.#{branch}.stackSync", mode)
        end

        # The SHA git-stack last pushed `branch` at, or "".
        def pushed_of(branch)
          Git.out("config --get branch.#{Git.sh(branch)}.stackPushed")
        end

        # Parent, base, anchor and mode go together, so none outlives the stack it pointed
        # into.
        def untrack!(branch)
          clear_parent(branch)
          clear_base(branch)
          Git::Config.unset("branch.#{branch}.stackAnchor")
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

        # The base for reparenting an existing branch: the merge-base, not the parent's
        # tip, since the branch may already have diverged. With no common ancestor it is
        # left unset, and `restack` computes a merge-base itself.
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
