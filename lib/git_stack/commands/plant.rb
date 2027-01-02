# frozen_string_literal: true

module GitStack
  module Commands
    # Register trunks alongside the existing ones.
    #
    # Reads `Stack::Trunks.configured`, which never auto-detects: detection raises in a
    # repo with no main/master -- exactly where `plant my-base` is needed -- and
    # elsewhere would plant `main` beside the name asked for.
    #
    # A planted branch keeps its `stackParent`, which readers ignore, so that `fell` is
    # an exact undo.
    class Plant < Command
      def initialize(args)
        super
        @names = args
      end

      def max_operands = -1

      def run
        return info(Stack::Trunks.summary) if @names.empty?

        refs = Git::Branches.all
        trunks = Stack::Trunks.configured
        @names.each do |name|
          raise Error, "branch '#{name}' does not exist" unless refs.include?(name)
          raise Error, "'#{name}' is already a trunk" if trunks.include?(name)

          Stack::Anchors.refuse_trunk!(name)
        end
        Stack::Trunks.check_repeats!(@names)

        # Only live names are carried over, or a dead one would look confirmed in the
        # summary. Appended, so the primary trunk stays first.
        live = Stack::Trunks.live(trunks)
        Stack::Trunks.register(@names)
        planted = live + @names
        Stack::Trunks.unregister(Stack::Trunks.configured.reject { planted.include?(it) })
        info "planted #{green(@names.join(", "))}; trunk(s): #{planted.join(", ")}"
        nil
      end
    end
  end
end
