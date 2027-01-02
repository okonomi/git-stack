# frozen_string_literal: true

module GitStack
  module Stack
    # An anchor is the branch a worktree tool makes for a worktree: it sits on a trunk
    # and carries no commits, and stacks grow on top of it. It is never a node of the
    # graph -- a stack created on it records the trunk as parent.
    #
    # `stackAnchor` goes on every branch of the stack: deleting a branch deletes its
    # config, and the root is deleted first, once it merges.
    class Anchors
      class << self
        # All of them exist, as `settle_vanished!` runs before any command does.
        def configured = Settings.values_of("stack.anchor")

        def registered?(branch) = configured.include?(branch)

        def register(names)
          names.each { Settings.add_value("stack.anchor", it) }
          nil
        end

        # Their stacks stay, as ordinary stacks on the trunk. They are released first:
        # once `names` are off the list, nothing would do it after an interruption.
        def unregister(names)
          names.each do |name|
            Members.new(AnchorMemberships.load.branches_on(name)).record_anchor("")
            Settings.unset_value("stack.anchor", name)
          end
          nil
        end

        # The anchors in words, for a command that lists them.
        def summary
          anchors = configured
          anchors.empty? ? "no anchor registered; run '#{PROG} anchor <branch>'" : "anchor(s): #{anchors.join(", ")}"
        end

        # Checked on every command: a worktree tool deletes the anchor without telling
        # git-stack, and so does `git branch -m`.
        def settle_vanished!
          anchors = configured
          return if anchors.empty?

          tips = Git::Branches.tips(anchors.map { Git::Branches.ref(it) })
          live = anchors.select { tips.key?(Git::Branches.ref(it)) }
          return if live.length == anchors.length

          renames = Git::Renames.load
          deleted = anchors.reject do |anchor|
            live.include?(anchor) || follow!(anchor, renames.new_name_of(anchor))
          end
          unregister(deleted)
          deleted.each do |gone|
            Output.info "anchor '#{gone}' no longer exists; unregistered it (its stacks stay on the trunk)"
          end
          nil
        end

        def refuse_parent!(candidate)
          return unless registered?(candidate)

          raise Error, "'#{candidate}' is an anchor, not a stack branch; check it out and run '#{PROG} create <name>' on it instead"
        end

        # As both, it would be drawn twice, and its stacks would rest on either.
        def refuse_trunk!(candidate)
          return unless registered?(candidate)

          raise Error, "anchor '#{candidate}' cannot be a trunk; run '#{PROG} unanchor #{candidate}' first"
        end

        # Given a parent, an anchor would be listed twice, as an anchor and as a stack
        # branch.
        def refuse_child!(branch, action)
          return unless registered?(branch)

          raise Error, "cannot #{action} anchor '#{branch}'; to make it a stack branch, run '#{PROG} unanchor #{branch}' first"
        end

        private

        # Make `now` the anchor that `old` was. False if it cannot be that one.
        #
        # The list comes last: as long as it has the old name, the next command finishes
        # what an interrupted one left.
        def follow!(old, now)
          return false unless moved_to?(now)

          Members.new(AnchorMemberships.load.branches_on(old)).record_anchor(now)
          Settings.replace_value("stack.anchor", old, now)
          Output.info "anchor '#{old}' was renamed to '#{now}'"
          true
        end

        # Whether `name`, which an anchor's name leads to, is that anchor. git moves the
        # mark along with the branch. Without it, `name` may be another branch, which had
        # the name before the anchor did.
        def moved_to?(name)
          return false if name.empty? || !Git::Branches.exist?(name)
          return false if registered?(name) || Trunks.configured.include?(name)

          branch = Branch.new(name)
          branch.parent.empty? && branch.anchor_used?
        end
      end
    end
  end
end
