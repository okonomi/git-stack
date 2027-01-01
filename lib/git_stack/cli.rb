# frozen_string_literal: true

module GitStack
  # The command line: which command it names, and the start of that command.
  class Cli
    # Every flag some command accepts (see `Commands::Command#accepts?`). Listed here as
    # well because they are lifted out of argv before the command is known; one left out
    # is rejected as an invalid option.
    COMMAND_FLAGS = %w[--delete --all --prune].freeze
    private_constant :COMMAND_FLAGS

    def initialize(argv)
      @argv = argv
    end

    def run
      # Lifted first: CRuby's `parse!` rejects any unregistered long option, so
      # `--delete` would be reported as an invalid global option.
      flags = @argv.select { command_flag?(it) }
      cleaned = @argv.reject { command_flag?(it) }

      cmd = parse_global_flags(cleaned)
      rest = []
      if cmd.empty?
        if cleaned.empty?
          cmd = "help"
        else
          cmd = cleaned.first
          rest = cleaned[1..]
        end
      end
      rest += flags

      # Not a method of its own: Spinel widens the type it would return.
      command =
        case cmd
        when "init"                 then Commands::Init.new(rest)
        when "plant"                then Commands::Plant.new(rest)
        when "fell"                 then Commands::Fell.new(rest)
        when "anchor"               then Commands::Anchor.new(rest)
        when "unanchor"             then Commands::Unanchor.new(rest)
        when "create", "b", "branch" then Commands::Create.new(rest)
        when "tree", "ls", "list"   then Commands::Tree.new(rest)
        when "up", "next"           then Commands::Up.new(rest)
        when "down", "prev"         then Commands::Down.new(rest)
        when "parent"               then Commands::Parent.new(rest)
        when "track"                then Commands::Track.new(rest)
        when "untrack"              then Commands::Untrack.new(rest)
        when "drop"                 then Commands::Drop.new(rest)
        when "restack"              then Commands::Restack.new(rest)
        when "sync"                 then Commands::Sync.new(rest)
        when "submit"               then Commands::Submit.new(rest)
        when "mode"                 then Commands::Mode.new(rest)
        when "merge"                then Commands::Merge.new(rest)
        when "version"              then Commands::Version.new(rest)
        when "help"                 then Commands::Help.new(rest)
        else
          Output.die("unknown command '#{cmd}' (try '#{PROG} help')")
        end
      command.start(cmd, rest)
    end

    private

    def command_flag?(arg) = COMMAND_FLAGS.include?(arg)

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
        Output.die(e.message)
      end
      leftover = argv.find { it.start_with?("-") }
      Output.die("invalid option: #{leftover}") unless leftover.nil?
      cmd
    end
  end
end
