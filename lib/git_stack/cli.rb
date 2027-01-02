# frozen_string_literal: true

module GitStack
  class Cli
    # Every flag some command accepts, needed before the command is known. One left out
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
          raise Error, "unknown command '#{cmd}' (try '#{PROG} help')"
        end
      command.check_and_run
    rescue Error => e
      Output.error(e.message)
      exit 1
    end

    private

    def command_flag?(arg) = COMMAND_FLAGS.include?(arg)

    # Take -h/-v out of `argv` and return "help", "version" or "". `parse!` passes over
    # a bare `-` and whatever follows `--`, hence the leftover check.
    def parse_global_flags(argv)
      cmd = ""
      parser = OptionParser.new
      parser.on("-h", "--help") { |_| cmd = "help" }
      parser.on("-v", "--version") { |_| cmd = "version" }
      begin
        # On a copy: `parse!` widens the array it is given. Written back, as it takes a
        # `--` out.
        left = argv.dup
        parser.parse!(left)
        argv.replace(left)
      rescue OptionParser::ParseError => e
        raise Error, e.message
      end
      leftover = argv.find { it.start_with?("-") }
      raise Error, "invalid option: #{leftover}" unless leftover.nil?

      cmd
    end
  end
end
