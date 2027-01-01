# frozen_string_literal: true

module GitStack
  # What has been read from git, for the classes that answer for it: `Stack::Config`,
  # `Stack::Trunks` and the like. Anything else asks those.
  #
  # Only what git was asked for. What is worked out from it, as `Stack::Topology` is,
  # gets passed along instead: `sync` needs the one from before a rewrite beside the one
  # from after. HEAD is asked for each time, as a replay moves it.
  class Context
    # Every key asked of `settings`: one left out reads as unset. Not all of git's, as a
    # byte this locale cannot read, in a user's name for one, would stop every command.
    KEYS = '^stack\.|^branch\..*\.(stack[a-z]*|remote|merge|pushremote)$|^remote\.pushdefault$'
    private_constant :KEYS

    @settings = nil

    class << self
      # Never changed once loaded: a write drops it, and the next read loads another.
      def settings = (@settings ||= Git::Settings.load(KEYS))

      # For after a git command that changes settings itself, as `branch -D` does.
      def expire
        @settings = nil
        nil
      end

      # Every write to git config goes through these, or a later read would be stale.
      #
      # `set` leaves alone a key that has the value already. It never loads settings to
      # find out: once one write has dropped them, that costs as much as writing.
      def set(key, value)
        return true if !@settings.nil? && @settings.local?(key, value)

        written(Git::Config.set(key, value))
      end

      def add_value(key, value) = written(Git::Config.add_value(key, value))
      def unset(key) = written(Git::Config.unset(key))
      def unset_all(key) = written(Git::Config.unset_all(key))

      private

      def written(done)
        expire
        done
      end
    end
  end
end
