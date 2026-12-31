# frozen_string_literal: true

module GitStack
  module Commands
    # Unregister anchors. Their stacks stay, as ordinary stacks on the trunk.
    class Unanchor < Command
      def initialize(args)
        @names = args
        nil
      end

      def run
        anchors = GitStack.configured_anchors
        return Anchor.new(@names).run if @names.empty?

        @names.each do |name|
          die("'#{name}' is not an anchor") unless anchors.include?(name)
        end

        left = anchors.reject { |name| @names.include?(name) }
        GitStack.set_anchors(left)
        @names.each { |name| GitStack.release_anchor(name) }
        gone = green(@names.join(", "))
        info(left.empty? ? "unanchored #{gone}; no anchor left" : "unanchored #{gone}; anchor(s): #{left.join(", ")}")
        nil
      end
    end
  end
end
