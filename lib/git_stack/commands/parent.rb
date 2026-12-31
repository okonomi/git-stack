# frozen_string_literal: true

module GitStack
  module Commands
    # Show the current branch's parent, or set it to the one named.
    class Parent < Command
      def initialize(args)
        @new_parent = GitStack.arg0(args)
        nil
      end

      def run
        branch = GitStack.current_branch
        trunks = GitStack.trunk_branches
        if @new_parent.empty?
          show(branch, trunks)
        else
          change!(branch, trunks)
        end
        nil
      end

      private

      def show(branch, trunks)
        puts GitStack.effective_parent(branch, trunks)
        # Only the read path looks for a note; setting a parent has none to print.
        GitStack.print_parent_note(branch, trunks)
        nil
      end

      def change!(branch, trunks)
        die("cannot set parent of trunk '#{branch}'") if GitStack.is_trunk?(branch, trunks)
        GitStack.refuse_anchor_child!(branch, "set parent of")
        GitStack.refuse_anchor_parent!(@new_parent)
        topology = StackRepository.load_topology(trunks)
        GitStack.refuse_github_fork!(topology, @new_parent, branch)
        topology.validate_new_parent!(branch, @new_parent, "setting it as parent")
        GitStack.reparent!(branch, @new_parent, "failed to set parent of '#{branch}'")
        info "parent of '#{branch}' set to '#{@new_parent}'"
        nil
      end
    end
  end
end
