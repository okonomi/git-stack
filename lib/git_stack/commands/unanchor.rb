# frozen_string_literal: true

module GitStack
  module Commands
    # Unregister anchors. Their stacks stay, as ordinary stacks on the trunk.
    class Unanchor < Command
      def initialize(args)
        super
        @names = args
      end

      def max_operands = -1

      def run
        return info(Stack::Anchors.summary) if @names.empty?

        anchors = Stack::Anchors.configured
        @names.each do |name|
          raise Error, "'#{name}' is not an anchor" unless anchors.include?(name)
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
