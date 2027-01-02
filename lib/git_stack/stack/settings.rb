# frozen_string_literal: true

module GitStack
  module Stack
    # The git config settings git-stack goes by, read from git once and remembered. For
    # the classes that answer for them, such as `Branch` and `Trunks`; anything else asks
    # those.
    class Settings
      # Every key that can be read here: one left out reads as unset. Not all of git's, as
      # a byte this locale cannot read, in a user's name for one, would stop every command.
      KEYS = '^stack\.|^branch\..*\.(stack[a-z]*|remote|merge|pushremote)$|^remote\.pushdefault$'
      private_constant :KEYS

      @snapshot = nil

      class << self
        def value_of(key) = snapshot.read_value(key)
        def values_of(key) = snapshot.read_values(key)
        def by_branch(variable) = snapshot.read_by_branch(variable)

        # "true", "false", or "" when `key` is unset or no boolean. Only git knows every
        # spelling, such as `on` or a key without a value, so it is asked about those.
        def boolean_of(key)
          return "" unless snapshot.listed?(key)

          value = value_of(key)
          %w[true false].include?(value) ? value : Git::Config.read_boolean_now(key)
        end

        # Past what is remembered, for a key another worktree may just have written.
        def value_now(key) = Git::Config.read_now(key)

        # Whether writing `value`, or unsetting for "", would change nothing.
        def recorded?(key, value) = snapshot.local?(key, value)

        # Every write to git config goes through these, or a later read would be stale.
        #
        # A list is changed one value at a time. Cleared and written anew, it would be lost
        # when that is interrupted, or lose what another worktree added meanwhile.
        #
        # `set` leaves alone a key that has the value already. It never loads a snapshot
        # to find out: once one write has dropped it, that costs as much as writing.
        def set(key, value)
          return if !@snapshot.nil? && @snapshot.local?(key, value)

          Git::Config.set(key, value)
          forget
        end

        def add_value(key, value)
          Git::Config.add_value(key, value)
          forget
        end

        def replace_value(key, old, value)
          Git::Config.replace_value(key, old, value)
          forget
        end

        def unset(key)
          Git::Config.unset(key)
          forget
        end

        def unset_value(key, value)
          Git::Config.unset_value(key, value)
          forget
        end

        def replace_all(key, value)
          Git::Config.replace_all(key, value)
          forget
        end

        # Have the next read ask git again. For after a git command that changes settings
        # itself, as `branch -D` does.
        def forget
          @snapshot = nil
          nil
        end

        private

        def snapshot = (@snapshot ||= Git::ConfigSnapshot.load(KEYS))
      end
    end
  end
end
