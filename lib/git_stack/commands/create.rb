# frozen_string_literal: true

module GitStack
  module Commands
    # Create a branch stacked on the current one, or on the parent named.
    class Create < Command
      def initialize(args)
        @name = GitStack.arg0(args)
        @named_parent = args.length > 1 ? args[1] : ""
        # What the branch is cut from; `run` fills these in.
        @below = ""
        @on_anchor = false
        nil
      end

      def run
        die("usage: #{PROG} create <branch-name> [parent]") if @name.empty?
        die("branch '#{@name}' already exists") if GitStack.branch_name_taken?(@name)

        @below = branch_below
        # On an anchor the stack rests on the anchor's trunk; elsewhere the new branch
        # joins whatever anchor its parent belongs to.
        @on_anchor = GitStack.configured_anchors.include?(@below)
        parent = @on_anchor ? GitStack.containing_trunk(@below, GitStack.trunk_branches) : @below
        anchor = @on_anchor ? @below : GitStack.get_anchor(@below)
        refuse_fork!
        mode = GitStack.git_out("config --get branch.#{GitStack.sh(@below)}.stackSync")
        start = start_ref

        make_branch!(parent, start)
        join_anchor(anchor) unless anchor.empty?
        GitStack.set_sync_mode(@name, mode) unless mode.empty?
        where = @on_anchor ? "#{cyan(parent)} (anchor #{cyan(@below)})" : cyan(GitStack.ref_label(start))
        info "created #{green(@name)} on top of #{where}"
        nil
      end

      private

      # HEAD is read only when no parent is named, so that naming one works from a
      # detached HEAD.
      def branch_below
        return GitStack.current_branch if @named_parent.empty?

        die("branch '#{@named_parent}' does not exist") unless GitStack.branch_ref_exists?(@named_parent)
        @named_parent
      end

      # Only a tracked branch can be in a github stack, so the topology's two scans
      # are skipped for the common `create` on a trunk.
      def refuse_fork!
        return nil if @on_anchor || GitStack.get_parent(@below).empty?

        GitStack.refuse_github_fork!(StackRepository.load_topology(GitStack.trunk_branches), @below, "")
        nil
      end

      # A named trunk is read as `restack` reads it, through its upstream. Without a
      # name the branch is cut from HEAD, where the user is standing.
      def start_ref
        if !@named_parent.empty? && GitStack.is_trunk?(@below, GitStack.trunk_branches)
          return TrunkRefs.load([@below]).ref_of(@below)
        end

        "refs/heads/#{@below}"
      end

      # Recorded before the branch exists: a config that cannot be written then stops
      # the command with nothing made, not with a branch that has no parent. The base
      # is the tip the branch is cut from -- the anchor's, which may lag its trunk.
      def make_branch!(parent, start)
        GitStack.set_parent(@name, parent)
        GitStack.record_tip_base(@name, start)
        # `--no-track`: git would make a remote start point the new branch's upstream.
        from = @named_parent.empty? ? "" : " --no-track #{GitStack.sh(start)}"
        err = GitStack.git_error("checkout -b #{GitStack.sh(@name)}#{from}")
        return nil if err.empty?

        GitStack.untrack!(@name)
        die("failed to create branch '#{@name}'. #{GitStack.git_says(err)}")
        nil
      end

      def join_anchor(anchor)
        GitStack.set_anchor(@name, anchor)
        GitStack.mark_anchor_used(anchor) if @on_anchor
        nil
      end
    end
  end
end
