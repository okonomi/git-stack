# frozen_string_literal: true

module GitStack
  module Stack
    # An anchor is the branch a worktree tool makes for a worktree: it sits on a
    # trunk and carries no commits, and stacks grow on top of it. It is never a node
    # of the graph -- a stack created on it records the trunk as parent -- so it is
    # never restacked and never a PR base.
    #
    # `stackAnchor` goes on every branch of the stack, not only the root: deleting a
    # branch deletes its whole `branch.<name>` config section, and the root is the
    # branch deleted first, once it merges.
    class Anchors
      # Every registered anchor, in config order. Shaped like `Trunks.configured`.
      def self.configured
        out = Git.out("config --get-all stack.anchor")
        out.split("\n").map { |line| line.strip }.reject { |name| name.empty? }.uniq
      end

      def self.save(anchors)
        # Fails when the key is absent, which is fine.
        Git::Config.unset_all("stack.anchor")
        anchors.each do |anchor|
          Git::Config.add_value("stack.anchor", anchor)
        end
      end

      # Unset `stackAnchor` on every branch that names `anchor`, for when the anchor
      # stops being one. Its stacks stay, as ordinary stacks on the trunk.
      def self.release(anchor)
        AnchorMemberships.load.branches_on(anchor).each do |name|
          Git::Config.unset("branch.#{name}.stackAnchor")
        end
        nil
      end

      # Unregister every anchor whose branch is gone and release its stacks, saying
      # so. Checked on every command, as `Trunks.load` checks the trunks: the
      # worktree tool deletes the anchor without telling git-stack, and a stack left
      # naming it would be scoped and drawn under nothing.
      def self.prune_vanished
        anchors = configured
        return nil if anchors.empty?

        live = anchors.select { |anchor| Git::Branches.exist?(anchor) }
        return nil if live.length == anchors.length

        save(live)
        anchors.reject { |anchor| live.include?(anchor) }.each do |gone|
          release(gone)
          Output.info "anchor '#{gone}' no longer exists; unregistered it (its stacks stay on the trunk)"
        end
        nil
      end

      # The registered anchors whose branch still exists.
      def self.live
        configured.select { |anchor| Git::Branches.exist?(anchor) }
      end

      # Dies unless `candidate` may become a parent. An anchor is not a graph node.
      def self.refuse_parent!(candidate)
        return nil unless configured.include?(candidate)

        Output.die("'#{candidate}' is an anchor, not a stack branch; check it out and run '#{PROG} create <name>' on it instead")
        nil
      end

      # Dies if `branch`, about to be given a parent, is an anchor: it would then be
      # listed twice, as an anchor and as a stack branch.
      def self.refuse_child!(branch, action)
        return nil unless configured.include?(branch)

        Output.die("cannot #{action} anchor '#{branch}'; to make it a stack branch, run '#{PROG} unanchor #{branch}' first")
        nil
      end
    end
  end
end
