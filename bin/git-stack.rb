#!/usr/bin/env ruby
# frozen_string_literal: true
#
# git-stack -- manage stacked branches with plain git.
#
# A "stack" is a chain of branches where each branch records a parent and the
# commit its parent sat at when the branch was stacked, in git config:
#
#     branch.<name>.stackParent = <parent-branch>
#     branch.<name>.stackBase   = <sha>
#
# stackBase exists because a plain `git rebase <parent>` cannot survive a parent
# that was squash-merged and deleted: its commits no longer match by patch-id, so
# git re-applies them and conflicts. `git rebase --onto <parent> <base>` skips
# everything below the recorded base.
#
# Trunks (main/master, and optionally others like git-flow's `develop`) are the
# multi-valued `stack.trunk` key, auto-detected on first use.
#
# Written in the subset of Ruby that Spinel's AOT compiler accepts, so `spin
# build` turns it into a native binary; it also runs unchanged under CRuby. Many
# roundabout-looking shapes here and in lib/git_stack/ keep Spinel's inferred
# types concrete -- the emitted-RBS golden in CI holds that line.

# Both ship with Spinel too, spliced into the program at compile time.
require "optparse"
require "set"

module GitStack
  PROG = "git stack"
  VERSION = "0.1.0"

  # Stamped with `spinel --version` by the Homebrew formula before `spin build`
  # (see Formula/git-stack.rb): a compiled binary cannot ask for its compiler's
  # revision at run time. An un-stamped build reports "unknown".
  SPINEL_REF = ""
end

require_relative "../lib/git_stack/output"
require_relative "../lib/git_stack/git"
require_relative "../lib/git_stack/trunks"
require_relative "../lib/git_stack/trunk_refs"
require_relative "../lib/git_stack/anchors"
require_relative "../lib/git_stack/anchor_memberships"
require_relative "../lib/git_stack/push"
require_relative "../lib/git_stack/sync_mode"
require_relative "../lib/git_stack/github"
require_relative "../lib/git_stack/fetches"
require_relative "../lib/git_stack/github_intake"
require_relative "../lib/git_stack/worktrees"
require_relative "../lib/git_stack/metadata"
require_relative "../lib/git_stack/parent_note"
require_relative "../lib/git_stack/ahead_behind"
require_relative "../lib/git_stack/topology"
require_relative "../lib/git_stack/snapshot"
require_relative "../lib/git_stack/repository"
require_relative "../lib/git_stack/workspace"
require_relative "../lib/git_stack/operands"
require_relative "../lib/git_stack/commands/command"
require_relative "../lib/git_stack/commands/init"
require_relative "../lib/git_stack/commands/plant"
require_relative "../lib/git_stack/commands/fell"
require_relative "../lib/git_stack/commands/anchor"
require_relative "../lib/git_stack/commands/unanchor"
require_relative "../lib/git_stack/commands/create"
require_relative "../lib/git_stack/commands/mode"
require_relative "../lib/git_stack/commands/up"
require_relative "../lib/git_stack/commands/down"
require_relative "../lib/git_stack/commands/parent"
require_relative "../lib/git_stack/commands/tree"
require_relative "../lib/git_stack/commands/track"
require_relative "../lib/git_stack/commands/untrack"
require_relative "../lib/git_stack/replay"
require_relative "../lib/git_stack/merged"
require_relative "../lib/git_stack/merged_branches"
require_relative "../lib/git_stack/restacker"
require_relative "../lib/git_stack/scope"
require_relative "../lib/git_stack/finish"
require_relative "../lib/git_stack/commands/restack"
require_relative "../lib/git_stack/commands/sync"
require_relative "../lib/git_stack/commands/drop"
require_relative "../lib/git_stack/commands/submit"
require_relative "../lib/git_stack/commands/merge"
require_relative "../lib/git_stack/commands/version"
require_relative "../lib/git_stack/commands/help"

module GitStack
  # --- dispatch ---------------------------------------------------------------

  # Command-level flags, as "<flag>\t<the one command that accepts it>". Listed, so
  # a typo like `--delet` is still rejected. The owner lives in the row because
  # these flags are lifted out of argv before the command is known.
  COMMAND_FLAGS = ["--delete\tdrop", "--all\tsync", "--prune\tsync"].freeze

  # The command that accepts `flag`, or "".
  def self.flag_owner(flag)
    row = COMMAND_FLAGS.find { |r| tab_head(r) == flag }
    row.nil? ? "" : tab_tail(row)
  end

  def self.command_flag?(arg)
    !flag_owner(arg).empty?
  end

  # Not nil: the golden pins `max_operands` as `(String) -> Integer`, and a nilable
  # return would widen everything it feeds. -1 already means "unlimited".
  UNKNOWN_COMMAND = -2

  # How many operands each command accepts: -1 for unlimited, UNKNOWN_COMMAND for a
  # name not listed.
  #
  # This duplicates `main`'s `case`, in the same order. Not folded into it: here an
  # unlisted command dies on its first run, whereas a `case` arm could simply omit
  # its guard and run unvalidated.
  def self.max_operands(cmd)
    case cmd
    when "init", "plant", "fell" then -1
    when "anchor", "unanchor" then -1
    when "mode" then 1
    when "create", "b", "branch" then 2
    when "tree", "ls", "list" then 0
    when "up", "next" then 1
    when "down", "prev" then 0
    when "parent", "track" then 1
    when "untrack" then 0
    when "drop" then 1
    when "restack", "sync", "submit", "merge", "version", "help" then 0
    else UNKNOWN_COMMAND
    end
  end

  # Reject what the dispatcher would otherwise absorb in silence, before touching the
  # repo: an extra operand (`create feat-b oops` ignored `oops`), or a lifted flag
  # reaching a command that does not own it. The latter reuses the unknown-option
  # wording, since to the user it is the same mistake.
  def self.validate_args!(cmd, args)
    max = max_operands(cmd)
    die("unknown command '#{cmd}' (try '#{PROG} help')") if max == UNKNOWN_COMMAND

    args.each do |arg|
      owner = flag_owner(arg)
      die("invalid option: #{arg}") if !owner.empty? && owner != cmd
    end
    return nil if max < 0

    operands = args.reject { |a| !operand?(a) }
    return nil if operands.length <= max

    die("'#{cmd}' takes no arguments") if max == 0

    die("'#{cmd}' takes at most #{max == 1 ? "one argument" : "#{max} arguments"}")
    nil
  end

  # Take -h/-v out of `argv`, wherever they appear, and return "help", "version" or
  # "".
  #
  # `parse!` raises on an unknown flag, but passes over a bare `-` and whatever
  # follows `--`. No branch name starts with a dash, so the leftover check refuses
  # those too.
  def self.parse_global_flags(argv)
    cmd = ""
    parser = OptionParser.new
    parser.on("-h", "--help") { |_| cmd = "help" }
    parser.on("-v", "--version") { |_| cmd = "version" }
    begin
      parser.parse!(argv)
    rescue OptionParser::ParseError => e
      die(e.message)
    end
    leftover = argv.find { |arg| arg.start_with?("-") }
    die("invalid option: #{leftover}") unless leftover.nil?
    cmd
  end

  def self.main(argv)
    # Lifted first: CRuby's `parse!` rejects any unregistered long option, so
    # `--delete` would be reported as an invalid global option.
    flags = argv.select { |a| command_flag?(a) }
    cleaned = argv.reject { |a| command_flag?(a) }

    cmd = parse_global_flags(cleaned)
    rest = []
    if cmd.empty?
      if cleaned.empty?
        cmd = "help"
      else
        cmd = cleaned[0]
        rest = cleaned[1..-1]
      end
    end
    rest += flags

    # Before `require_repo`: a bad command line is wrong in any directory.
    validate_args!(cmd, rest)

    repo_optional = cmd == "version" || cmd == "help"
    unless repo_optional
      require_repo
      prune_vanished_anchors
    end

    case cmd
    when "init"                 then Commands::Init.new(rest).run
    when "plant"                then Commands::Plant.new(rest).run
    when "fell"                 then Commands::Fell.new(rest).run
    when "anchor"               then Commands::Anchor.new(rest).run
    when "unanchor"             then Commands::Unanchor.new(rest).run
    when "create", "b", "branch" then Commands::Create.new(rest).run
    when "tree", "ls", "list"   then Commands::Tree.new(rest).run
    when "up", "next"           then Commands::Up.new(rest).run
    when "down", "prev"         then Commands::Down.new(rest).run
    when "parent"               then Commands::Parent.new(rest).run
    when "track"                then Commands::Track.new(rest).run
    when "untrack"              then Commands::Untrack.new(rest).run
    when "drop"                 then Commands::Drop.new(rest).run
    when "restack"              then Commands::Restack.new(rest).run
    when "sync"                 then Commands::Sync.new(rest).run
    when "submit"               then Commands::Submit.new(rest).run
    when "mode"                 then Commands::Mode.new(rest).run
    when "merge"                then Commands::Merge.new(rest).run
    when "version"              then Commands::Version.new(rest).run
    when "help"                 then Commands::Help.new(rest).run
    else
      die("unknown command '#{cmd}' (try '#{PROG} help')")
    end
    # Explicit nil: the `case`'s mixed branch types would widen to untyped.
    nil
  end
end

GitStack.main(ARGV)
