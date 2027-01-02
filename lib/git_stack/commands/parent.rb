# frozen_string_literal: true

module GitStack
  module Commands
    class Parent < Command
      def initialize(args)
        super
        @new_parent = Operands.arg0(args)
      end

      def max_operands = 1

      def run
        branch = Git::Head.branch
        trunks = Stack::Trunks.load
        if @new_parent.empty?
          show(Stack::Branch.new(branch), trunks)
        else
          change!(branch, trunks)
        end
        nil
      end

      private

      def show(branch, trunks)
        puts branch.effective_parent(trunks)
        # On stderr, clear of the answer a script reads.
        note = Stack::ParentNote.look_up(branch, trunks)
        info note unless note.empty?
        nil
      end

      def change!(branch, trunks)
        raise Error, "cannot set parent of trunk '#{branch}'" if trunks.member?(branch)

        Stack::Anchors.refuse_child!(branch, "set parent of")
        Stack::Anchors.refuse_parent!(@new_parent)
        placement = Stack::Placement.new(Stack::Branch.new(branch), Stack::Branch.new(@new_parent), Stack::Topology.load(trunks))
        placement.check!("setting it as parent")
        joined = placement.make!
        info "'#{branch}' is now in #{joined} mode, like the stack it joined" unless joined.empty?
        info "parent of '#{branch}' set to '#{@new_parent}'"
        nil
      end
    end
  end
end
