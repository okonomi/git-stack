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

        def registered?(branch) = configured.include?(branch)

        def save(anchors)
          Settings.unset_all("stack.anchor")
          anchors.each do |anchor|
            Settings.add_value("stack.anchor", anchor)
          end
        end

        # The anchors in words, for a command that lists them.
        def summary
          anchors = configured
          anchors.empty? ? "no anchor registered; run '#{PROG} anchor <branch>'" : "anchor(s): #{anchors.join(", ")}"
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
      end
    end
  end
end
