# frozen_string_literal: true

module GitStack
  module Commands
    # Show the current branch's parent, or set it to the one named.
    class Parent < Command
      def max_operands = 1

      def initialize(args)
        @new_parent = Operands.arg0(args)
      end

      def run
        branch = Git::Head.branch
        trunks = Stack::Trunks.load
        if @new_parent.empty?
          show(branch, trunks)
        else
          change!(branch, trunks)
        end
        nil
      end

      private

      def show(branch, trunks)
        puts Stack::Config.effective_parent(branch, trunks)
        # Only the read path looks for a note; setting a parent has none to print.
        Stack::ParentNote.show(branch, trunks)
        nil
      end

      def change!(branch, trunks)
        die("cannot set parent of trunk '#{branch}'") if trunks.member?(branch)
        Stack::Anchors.refuse_child!(branch, "set parent of")
        Stack::Anchors.refuse_parent!(@new_parent)
        topology = Stack::Repository.load_topology(trunks)
        Github.refuse_fork!(topology, @new_parent, branch)
        topology.validate_new_parent!(branch, @new_parent, "setting it as parent")
        Stack::Config.reparent!(branch, @new_parent, "failed to set parent of '#{branch}'")
        info "parent of '#{branch}' set to '#{@new_parent}'"
        nil
      end
    end
  end
end
