# frozen_string_literal: true

module GitStack
  module Commands
    class Create < Command
      def initialize(args)
        @name = Operands.arg0(args)
        @named_parent = args.length > 1 ? args[1] : ""
        # What the branch is cut from; `run` fills these in.
        @below = ""
        @on_anchor = false
      end

      def max_operands = 2

      def run
        die("usage: #{PROG} create <branch-name> [parent]") if @name.empty?
        die("branch '#{@name}' already exists") if Git::Branches.name_taken?(@name)

        @below = branch_below
        # On an anchor the stack rests on the anchor's trunk; elsewhere the new branch
        # joins whatever anchor its parent belongs to.
        @on_anchor = Stack::Anchors.configured.include?(@below)
        parent = @on_anchor ? trunks.containing(@below) : @below
        below = Stack::Branch.new(@below)
        anchor = @on_anchor ? @below : below.anchor
        refuse_fork!
        mode = below.own_sync_mode
        start = start_ref
        base = Git.out("rev-parse --verify --quiet #{Git.sh(start)}")
        die("'#{Git::Branches.label(start)}' has no commits yet; make the first one before stacking on it") if base.empty?

        make_branch!(parent, start, base)
        join_anchor(anchor) unless anchor.empty?
        Stack::Branch.new(@name).set_sync_mode(mode) unless mode.empty?
        where = @on_anchor ? "#{cyan(parent)} (anchor #{cyan(@below)})" : cyan(Git::Branches.label(start))
        info "created #{green(@name)} on top of #{where}"
        nil
      end

      private

      # Loaded only by a `create` that asks: the common one, on a trunk, does not.
      def trunks
        @trunks ||= Stack::Trunks.load
      end

      # HEAD is read only when no parent is named, so that naming one works from a
      # detached HEAD.
      def branch_below
        return Git::Head.branch if @named_parent.empty?

        # An anchor was seen to exist when the command started.
        known = Stack::Anchors.configured.include?(@named_parent) || Git::Branches.exist?(@named_parent)
        die("branch '#{@named_parent}' does not exist") unless known
        @named_parent
      end

      # Only a tracked branch can be in a github stack, so the topology's two scans
      # are skipped for the common `create` on a trunk.
      def refuse_fork!
        return if @on_anchor || Stack::Branch.new(@below).parent.empty?

        Stack::Repository.load_topology(trunks).refuse_github_fork!(@below, "")
        nil
      end

      # A named trunk is read as `restack` reads it, through its upstream.
      def start_ref
        if !@named_parent.empty? && trunks.member?(@below)
          return Stack::TrunkRefs.load(Stack::Trunks.new([@below])).ref_of(@below)
        end

        "refs/heads/#{@below}"
      end

      # Recorded before the branch exists: a config that cannot be written then leaves
      # nothing made, not a branch without a parent.
      def make_branch!(parent, start, base)
        branch = Stack::Branch.new(@name)
        branch.set_parent(parent)
        branch.set_base(base)
        # `--no-track`: git would make a remote start point the new branch's upstream.
        from = @named_parent.empty? ? "" : " --no-track #{Git.sh(start)}"
        err = Git.error("checkout -b #{Git.sh(@name)}#{from}")
        return if err.empty?

        branch.untrack!
        die("failed to create branch '#{@name}'. #{Git.says(err)}")
        nil
      end

      def join_anchor(anchor)
        Stack::Branch.new(@name).set_anchor(anchor)
        Stack::Branch.new(anchor).mark_anchor_used if @on_anchor
        nil
      end
    end
  end
end
