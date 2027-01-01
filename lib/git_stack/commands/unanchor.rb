# frozen_string_literal: true

module GitStack
  module Commands
    # Unregister anchors. Their stacks stay, as ordinary stacks on the trunk.
    class Unanchor < Command
      def initialize(args)
        @names = args
      end

      def max_operands = -1

      def run
        anchors = Stack::Anchors.configured
        return Anchor.new(@names).run if @names.empty?

        @names.each do |name|
          die("'#{name}' is not an anchor") unless anchors.include?(name)
        end

        left = anchors.reject { @names.include?(it) }
        Stack::Anchors.save(left)
        @names.each { Stack::Anchors.release(it) }
        gone = green(@names.join(", "))
        info(left.empty? ? "unanchored #{gone}; no anchor left" : "unanchored #{gone}; anchor(s): #{left.join(", ")}")
        nil
      end
    end
  end
end
