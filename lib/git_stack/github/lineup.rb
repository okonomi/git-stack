# frozen_string_literal: true

module GitStack
  class Github
    # The pull requests of a stack's branches, bottom first, and the GitHub stack they
    # are to make up.
    #
    # GitHub changes no base within a stack and adds to one only on top, so a stack that
    # does not fit is taken apart before anything else is changed, and built anew.
    class Lineup
      # `branches` are bottom first, and `parents` what each is on.
      def initialize(branches, parents)
        @branches = branches
        @parents = parents
        # Arrays of text, as one of `PullRequest` widens to untyped under Spinel.
        @numbers = [""].drop(1)
        @bases = [""].drop(1)
        @stacks = [""].drop(1)
        # The GitHub stack to extend, or "", and how many of the branches are in it.
        @stack = ""
        @stacked = 0
        # What someone else's GitHub stack holds, if it is to be left as it is.
        @foreign = [""].drop(1)
        login = Github.owner
        branches.each do |name|
          pr = Github.open_pr(login, name)
          @numbers << pr.number
          @bases << pr.base
          @stacks << pr.stack
        end
      end

      # Open the pull requests that are missing and stack them all. `parent_refs` has,
      # for each branch, the spec of what its commits are counted from.
      def submit!(parent_refs)
        login = Github.owner
        # All before the first change.
        @branches.each_with_index { |name, i| Github.refuse_merged!(login, name) if @numbers[i].empty? }
        make_room!
        opened = []
        @branches.each_with_index do |name, i|
          number = @numbers[i]
          if number.empty?
            number = Github.create_pr!(name, @parents[i], Git::Rev.new(parent_refs[i] || ""))
          else
            retarget!(i)
          end
          opened << number
        end
        @numbers = opened
        stack!
        nil
      end

      # Stack the pull requests there are. Only the run from the bottom that has them
      # counts: a GitHub stack cannot skip a layer.
      def register!
        count = @numbers.index(&:empty?) || @numbers.length
        left = @numbers.length - count
        @branches = @branches.first(count)
        @numbers = @numbers.first(count)
        make_room!
        @branches.each_index { retarget!(it) }
        stack!
        Output.info "#{left} branch(es) have no pull request yet; '#{PROG} submit' opens them" if left > 0
        nil
      end

      private

      # Find the GitHub stack to extend, or take apart what is in the way.
      def make_room!
        found = @stacks.first(@branches.length).reject(&:empty?).uniq
        return if found.empty?

        @stack = found.first || ""
        return if found.length == 1 && fits?(Github.contents_of(@stack))

        kept = found.find { holds_others?(it) } || ""
        unless kept.empty?
          @stack = kept
          @foreign = Github.contents_of(kept).open_numbers
          return
        end
        found.each do |stack|
          Output.info "taking GitHub stack ##{stack} apart, as it no longer matches this one"
          Github.take_apart!(stack)
        end
        @stack = ""
        nil
      end

      # Whether a GitHub stack, holding `held`, needs at most more on top.
      def fits?(held)
        return false if @branches.each_index.any? { !@stacks[it].empty? && @bases[it] != @parents[it] }

        # A closed pull request on top is in the way only of adding one.
        whole = held.open_numbers == @numbers
        @stacked = whole ? @numbers.length : held.numbers.length
        whole || @numbers.first(@stacked) == held.numbers
      end

      # Whether an open pull request in `stack` has a branch that was never stacked in this
      # repository. It was put there on github.com, which is not ours to undo.
      def holds_others?(stack)
        remote = Stack::Push.remote_for(@branches.first)
        Github.contents_of(stack).open_heads.any? { !Stack::Push.stacked_here?(it, remote) }
      end

      def retarget!(index)
        return if @bases[index] == @parents[index]
        # GitHub would refuse.
        return if !@foreign.empty? && !@stacks[index].empty?

        Github.retarget!(@numbers[index], @branches[index], @parents[index])
        nil
      end

      def stack!
        unless @foreign.empty?
          Output.warning "GitHub stack ##{@stack} holds #{list(@foreign)}, but this stack is #{list(@numbers)}; " \
                         "leaving it as it is -- fix it on github.com, or run '#{PROG} mode local'"
          return
        end
        if @stack.empty?
          return if @numbers.length < 2

          Output.info "created GitHub stack ##{Github.create_stack!(@numbers)}: #{list(@numbers)}"
          return
        end
        rest = @numbers.drop(@stacked)
        return if rest.empty?

        Github.extend_stack!(@stack, rest)
        Output.info "added #{list(rest)} to GitHub stack ##{@stack}"
        nil
      end

      def list(numbers) = numbers.map { "##{it}" }.join(", ")
    end
  end
end
