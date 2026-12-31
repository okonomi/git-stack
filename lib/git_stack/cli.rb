# frozen_string_literal: true

module GitStack
  # The command line: which command it names, whether its flags and operands fit, and
  # the run of that command.
  class Cli
    # Command-level flags, as "<flag>\t<the one command that accepts it>". Listed, so
    # a typo like `--delet` is still rejected. The owner lives in the row because
    # these flags are lifted out of argv before the command is known.
    COMMAND_FLAGS = ["--delete\tdrop", "--all\tsync", "--prune\tsync"].freeze

    # Not nil: the golden pins `max_operands` as `(String) -> Integer`, and a nilable
    # return would widen everything it feeds. -1 already means "unlimited".
    UNKNOWN_COMMAND = -2

    def initialize(argv)
      @argv = argv
      nil
    end

    def run
      # Lifted first: CRuby's `parse!` rejects any unregistered long option, so
      # `--delete` would be reported as an invalid global option.
      flags = @argv.select { |a| command_flag?(a) }
      cleaned = @argv.reject { |a| command_flag?(a) }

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
        GitStack.require_repo
        GitStack.prune_vanished_anchors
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
        GitStack.die("unknown command '#{cmd}' (try '#{PROG} help')")
      end
      # Explicit nil: the `case`'s mixed branch types would widen to untyped.
      nil
    end

    private

    # The command that accepts `flag`, or "".
    def flag_owner(flag)
      row = COMMAND_FLAGS.find { |r| GitStack.tab_head(r) == flag }
      row.nil? ? "" : GitStack.tab_tail(row)
    end

    def command_flag?(arg)
      !flag_owner(arg).empty?
    end

    # How many operands each command accepts: -1 for unlimited, UNKNOWN_COMMAND for a
    # name not listed.
    #
    # This duplicates `run`'s `case`, in the same order. Not folded into it: here an
    # unlisted command dies on its first run, whereas a `case` arm could simply omit
    # its guard and run unvalidated.
    def max_operands(cmd)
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
    def validate_args!(cmd, args)
      max = max_operands(cmd)
      GitStack.die("unknown command '#{cmd}' (try '#{PROG} help')") if max == UNKNOWN_COMMAND

      args.each do |arg|
        owner = flag_owner(arg)
        GitStack.die("invalid option: #{arg}") if !owner.empty? && owner != cmd
      end
      return nil if max < 0

      operands = args.reject { |a| !GitStack.operand?(a) }
      return nil if operands.length <= max

      GitStack.die("'#{cmd}' takes no arguments") if max == 0

      GitStack.die("'#{cmd}' takes at most #{max == 1 ? "one argument" : "#{max} arguments"}")
      nil
    end

    # Take -h/-v out of `argv`, wherever they appear, and return "help", "version" or
    # "".
    #
    # `parse!` raises on an unknown flag, but passes over a bare `-` and whatever
    # follows `--`. No branch name starts with a dash, so the leftover check refuses
    # those too.
    def parse_global_flags(argv)
      cmd = ""
      parser = OptionParser.new
      parser.on("-h", "--help") { |_| cmd = "help" }
      parser.on("-v", "--version") { |_| cmd = "version" }
      begin
        parser.parse!(argv)
      rescue OptionParser::ParseError => e
        GitStack.die(e.message)
      end
      leftover = argv.find { |arg| arg.start_with?("-") }
      GitStack.die("invalid option: #{leftover}") unless leftover.nil?
      cmd
    end
  end
end
