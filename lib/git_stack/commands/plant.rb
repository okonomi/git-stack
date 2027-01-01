# frozen_string_literal: true

module GitStack
  module Commands
    # Register trunks alongside the existing ones. `init` needs the whole list
    # retyped, and a name left out silently unregisters that trunk.
    #
    # Reads `Stack::Trunks.configured`, not `Stack::Trunks.load`, so it never
    # auto-detects: that dies in a repo with no main/master -- exactly where `plant
    # my-base` is needed -- and elsewhere would plant `main` beside the name asked
    # for.
    #
    # A planted branch keeps its `stackParent`. Every reader ignores a trunk's parent,
    # and keeping it makes `fell` an exact undo.
    class Plant < Command
      def initialize(args)
        @names = args
      end

      def max_operands = -1

      def run
        return Stack::Trunks.report if @names.empty?

        refs = Git::Branches.all
        trunks = Stack::Trunks.configured
        @names.each do |name|
          # Not shared with `Init`'s loop: the per-name checks differ, and splitting
          # them would change which error `plant <a-trunk> <no-such-branch>` gets.
          die("branch '#{name}' does not exist") unless refs.include?(name)
          # Not a silent no-op: the list is a set, so planting again cannot be meant.
          die("'#{name}' is already a trunk") if trunks.include?(name)
        end
        Stack::Trunks.check_repeats!(@names)

        # Appended: config order is precedence, so the primary trunk stays first. Only
        # live names are carried over, or a dead one would look confirmed in the
        # summary. `Stack::Trunks.live` re-asks existence rather than taking `refs`, which
        # would put a Set in a signature that is otherwise concrete.
        planted = Stack::Trunks.live(trunks) + @names
        Stack::Trunks.save(planted)
        info "planted #{green(@names.join(", "))}; trunk(s): #{planted.join(", ")}"
        nil
      end
    end
  end
end
