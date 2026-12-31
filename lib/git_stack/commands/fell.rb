# frozen_string_literal: true

module GitStack
  module Commands
    # Unregister trunks, keeping the rest. Config only: the branch stays as an
    # untracked branch, and stacks on it are drawn as detached roots.
    #
    # Felling the last trunk is allowed and leaves the key unset, so the next command
    # auto-detects. That is how a wrong detection is undone without an `init` naming
    # the very branch you wanted gone.
    #
    # Reads `configured_trunks`, not the live list, so a dead name can still be
    # felled: when it is the last name and nothing is detectable, `trunk_branches`
    # dies before it can prune it.
    class Fell < Command
      def initialize(args)
        @names = args
        nil
      end

      def run
        return GitStack.report_trunks if @names.empty?

        trunks = GitStack.configured_trunks
        # Asked once, before removing anything, so each dead name is announced once. The
        # removal works on this list: a remainder of only dead names reads as empty, and
        # the next command would re-detect the branch just felled.
        live = GitStack.live_trunks(trunks)
        # With no live configured trunk, the trunk in force is a detection. Asked only
        # then, since the ladder costs several `git` calls.
        detected = live.empty? ? GitStack.detect_trunk_or_empty : ""
        refuse_unregistered!(trunks, detected)
        GitStack.check_trunk_repeats!(@names)

        # Order kept, so felling the primary promotes the next name.
        left = live.reject { |name| @names.include?(name) }
        GitStack.set_trunks(left)
        if left.empty?
          # Detection reads refs only, never `stack.trunk`, so `detected` is still right
          # when it was asked.
          report_none_left(live.empty? ? detected : GitStack.detect_trunk_or_empty)
        else
          info "felled #{green(@names.join(", "))}; trunk(s): #{left.join(", ")}"
        end
        nil
      end

      private

      def refuse_unregistered!(trunks, detected)
        @names.each do |name|
          next if GitStack.is_trunk?(name, trunks)

          # An unset key is what asks for detection, so "removing" the detected trunk
          # would change nothing. Point at registering the one wanted instead.
          if !detected.empty? && name == detected
            die("'#{name}' is auto-detected, not registered; run '#{PROG} init <branch>' or '#{PROG} plant <branch>' to register the trunk you want")
          end
          die("'#{name}' is not a trunk")
        end
        nil
      end

      # Says which branch the next command will detect, `now`, or that none is left.
      def report_none_left(now)
        felled = green(@names.join(", "))
        if now.empty?
          info "felled #{felled}; no trunk left, and none to detect -- the next command will ask for '#{PROG} init <branch>'"
        else
          info "felled #{felled}; no trunk left -- the next command will auto-detect #{cyan(now)}"
        end
        nil
      end
    end
  end
end
