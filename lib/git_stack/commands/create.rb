# frozen_string_literal: true

module GitStack
  module Commands
    # Create a branch stacked on the current one, or on the parent named.
    class Create < Command
      def max_operands = 2

      def initialize(args)
        @name = Operands.arg0(args)
        @named_parent = args.length > 1 ? args[1] : ""
        # What the branch is cut from; `run` fills these in.
        @below = ""
        @on_anchor = false
      end

      def run
        die("usage: #{PROG} create <branch-name> [parent]") if @name.empty?
        die("branch '#{@name}' already exists") if Git::Branches.name_taken?(@name)

        @below = branch_below
        # On an anchor the stack rests on the anchor's trunk; elsewhere the new branch
        # joins whatever anchor its parent belongs to.
        @on_anchor = Stack::Anchors.configured.include?(@below)
        parent = @on_anchor ? Stack::Trunks.load.containing(@below) : @below
        anchor = @on_anchor ? @below : Stack::Config.anchor_of(@below)
        refuse_fork!
        mode = Git.out("config --get branch.#{Git.sh(@below)}.stackSync")
        start = start_ref

        make_branch!(parent, start)
        join_anchor(anchor) unless anchor.empty?
        Stack::Config.set_sync_mode(@name, mode) unless mode.empty?
        where = @on_anchor ? "#{cyan(parent)} (anchor #{cyan(@below)})" : cyan(Git::Branches.label(start))
        info "created #{green(@name)} on top of #{where}"
        nil
      end

      private

      # HEAD is read only when no parent is named, so that naming one works from a
      # detached HEAD.
      def branch_below
        return Git::Head.branch if @named_parent.empty?

        die("branch '#{@named_parent}' does not exist") unless Git::Branches.exist?(@named_parent)
        @named_parent
      end

      # Only a tracked branch can be in a github stack, so the topology's two scans
      # are skipped for the common `create` on a trunk.
      def refuse_fork!
        return if @on_anchor || Stack::Config.parent_of(@below).empty?

        Github.refuse_fork!(Stack::Repository.load_topology(Stack::Trunks.load), @below, "")
        nil
      end

      # A named trunk is read as `restack` reads it, through its upstream. Without a
      # name the branch is cut from HEAD, where the user is standing.
      def start_ref
        if !@named_parent.empty? && Stack::Trunks.load.member?(@below)
          return Stack::TrunkRefs.load(Stack::Trunks.new([@below])).ref_of(@below)
        end

        "refs/heads/#{@below}"
      end

      # Recorded before the branch exists: a config that cannot be written then stops
      # the command with nothing made, not with a branch that has no parent. The base
      # is the tip the branch is cut from -- the anchor's, which may lag its trunk.
      def make_branch!(parent, start)
        Stack::Config.set_parent(@name, parent)
        Stack::Config.record_tip_base(@name, start)
        # `--no-track`: git would make a remote start point the new branch's upstream.
        from = @named_parent.empty? ? "" : " --no-track #{Git.sh(start)}"
        err = Git.error("checkout -b #{Git.sh(@name)}#{from}")
        return if err.empty?

        Stack::Config.untrack!(@name)
        die("failed to create branch '#{@name}'. #{Git.says(err)}")
        nil
      end

      def join_anchor(anchor)
        Stack::Config.set_anchor(@name, anchor)
        Stack::Config.mark_anchor_used(anchor) if @on_anchor
        nil
      end
    end
  end
end
