# frozen_string_literal: true

module GitStack
  class Git
    # Reading one setting afresh, and every write to git config, which may have to wait
    # for a lock. Called by `Stack::Settings` alone, which after a write drops what it had
    # read.
    #
    # One that fails raises here, so that no caller has to check. Unsetting an absent key
    # is no failure.
    class Config
      # git fails at once on a held config lock, with no timeout setting like refs'
      # `core.filesRefLockTimeout`, so two worktrees restacking together would clash.
      LOCK_TRIES = 20
      LOCK_PAUSE = 0.05
      private_constant :LOCK_TRIES, :LOCK_PAUSE

      class << self
        # The value git has for `key` now, or "".
        def read_now(key)
          Git.out("config --get #{Git.sh(key)}")
        end

        # That as "true" or "false", or "" when it is no boolean.
        def read_boolean_now(key)
          Git.out_or_empty("config --type=bool --get #{Git.sh(key)}")
        end

        def set(key, value)
          write("#{Git.sh(key)} #{Git.sh(value)}")
        end

        # Not `add`: Spinel then types it by every `add` in the program, and it widens to
        # untyped.
        def add_value(key, value)
          write("--add #{Git.sh(key)} #{Git.sh(value)}")
        end

        # Put `value` where `old` is among the values of `key`, in one write.
        def replace_value(key, old, value)
          write("--fixed-value --replace-all #{Git.sh(key)} #{Git.sh(value)} #{Git.sh(old)}")
        end

        def unset(key)
          write("--unset #{Git.sh(key)}")
        end

        # Take `value` from the values of `key`.
        def unset_value(key, value)
          write("--fixed-value --unset-all #{Git.sh(key)} #{Git.sh(value)}")
        end

        # Put `value` where all the values of `key` are, in one write.
        def replace_all(key, value)
          write("--replace-all #{Git.sh(key)} #{Git.sh(value)}")
        end

        private

        def write(args)
          tries = 1
          while locked_out?(args)
            give_up! if tries == LOCK_TRIES
            tries += 1
            sleep(LOCK_PAUSE)
          end
          nil
        end

        # Try to write once. True when another git holds the lock.
        #
        # `LC_ALL=C` because the failure is told apart by git's message.
        def locked_out?(args)
          err = `LC_ALL=C #{Git.command("config #{args}")} 2>&1 >/dev/null`
          # git fails without a word only when the key to unset is absent.
          return false if $? == 0 || err.empty?
          # A read-only `.git` cannot be locked either, but has no lock to wait for:
          # naming one would send the user after a file that is not there.
          return true if err.include?("could not lock config file") && err.include?("File exists")

          raise Error, "cannot write git config. #{Git.says(err)}"
        end

        # A lock still held after every try is a leftover from a killed git. It is left
        # for the user to remove, as it may yet belong to a live write.
        def give_up!
          lock = "#{Git.out("rev-parse --path-format=absolute --git-common-dir")}/config.lock"
          raise Error, "git config is locked by '#{lock}'.\n" \
                       "If no git command is running, a killed one left it behind; remove it and re-run."
        end
      end
    end
  end
end
