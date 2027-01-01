# frozen_string_literal: true

module GitStack
  class Git
    # Every write to git config, which may have to wait for a lock, and reading a key
    # that holds several values.
    #
    # A write is false when git fails for another reason, such as unsetting an absent
    # key, which callers ignore.
    class Config
      # git fails at once on a held config lock, with no timeout setting like refs'
      # `core.filesRefLockTimeout`, so two worktrees restacking together would clash.
      LOCK_TRIES = 20
      LOCK_PAUSE = 0.05
      private_constant :LOCK_TRIES, :LOCK_PAUSE

      class << self
        # `map`/`reject` rather than filling a fresh `[]` from a block, here and
        # wherever git-stack filters a `split`: that widens to `Array[untyped]` under
        # Spinel.
        #
        # `uniq` because a hand-written `config --add` can list a value twice (#83).
        def get_all(key)
          Git.out("config --get-all #{Git.sh(key)}").split("\n").map(&:strip).reject(&:empty?).uniq
        end

        def set(key, value)
          write("#{Git.sh(key)} #{Git.sh(value)}")
        end

        # Not `add`: Spinel then types it by every `add` in the program, and it widens to
        # untyped.
        def add_value(key, value)
          write("--add #{Git.sh(key)} #{Git.sh(value)}")
        end

        def unset(key)
          write("--unset #{Git.sh(key)}")
        end

        def unset_all(key)
          write("--unset-all #{Git.sh(key)}")
        end

        private

        # A lock still held after every try is a leftover from a killed git. It is left
        # for the user to remove, as it may yet belong to a live write.
        #
        # `LC_ALL=C` because the failure is told apart by git's message.
        def write(args)
          LOCK_TRIES.times do |tries|
            sleep(LOCK_PAUSE) if tries > 0
            err = `LC_ALL=C git config #{args} 2>&1 >/dev/null`
            return true if $? == 0
            return false unless err.include?("could not lock config file")

            # No lock to wait for, as with a read-only `.git`: naming one would send the
            # user after a file that is not there.
            Output.die("cannot write git config: #{err.strip.delete_prefix("error: ")}") unless err.include?("File exists")
          end
          lock = "#{Git.out("rev-parse --path-format=absolute --git-common-dir")}/config.lock"
          Output.die("git config is locked by '#{lock}'.\n" \
                     "If no git command is running, a killed one left it behind; remove it and re-run.")
          false
        end
      end
    end
  end
end
