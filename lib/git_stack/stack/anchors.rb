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
        # All of them exist, as `prune_vanished` runs before any command does.
        def configured = Settings.values_of("stack.anchor")

        def save(anchors)
          Settings.unset_all("stack.anchor")
          anchors.each do |anchor|
            Settings.add_value("stack.anchor", anchor)
          end
        end

        # What `anchor` and `unanchor` print without arguments.
        def report
          anchors = configured
          Output.info(anchors.empty? ? "no anchor registered; run '#{PROG} anchor <branch>'" : "anchor(s): #{anchors.join(", ")}")
          nil
        end

        # For when `anchor` stops being one. Its stacks stay, as ordinary stacks on the
        # trunk.
        def release(anchor)
          Members.new(AnchorMemberships.load.branches_on(anchor)).record_anchor("")
          nil
        end

        # Checked on every command: a worktree tool deletes the anchor without telling
        # git-stack.
        def prune_vanished
          anchors = configured
          return if anchors.empty?

          live = anchors.select { Git::Branches.exist?(it) }
          return if live.length == anchors.length

          save(live)
          anchors.reject { live.include?(it) }.each do |gone|
            release(gone)
            Output.info "anchor '#{gone}' no longer exists; unregistered it (its stacks stay on the trunk)"
          end
          nil
        end

        def refuse_parent!(candidate)
          return unless configured.include?(candidate)

          Output.die("'#{candidate}' is an anchor, not a stack branch; check it out and run '#{PROG} create <name>' on it instead")
          nil
        end

        # As both, it would be drawn twice, and its stacks would rest on either.
        def refuse_trunk!(candidate)
          return unless configured.include?(candidate)

          Output.die("anchor '#{candidate}' cannot be a trunk; run '#{PROG} unanchor #{candidate}' first")
          nil
        end

        # Given a parent, an anchor would be listed twice, as an anchor and as a stack
        # branch.
        def refuse_child!(branch, action)
          return unless configured.include?(branch)

          Output.die("cannot #{action} anchor '#{branch}'; to make it a stack branch, run '#{PROG} unanchor #{branch}' first")
          nil
        end
      end
    end
  end
end
