# frozen_string_literal: true

module GitStack
  # Dies listing the branches `Restacker#restack` skipped, if any, in place of
  # `done.`: a partial restack must not read as success to a script.
  def self.report_skipped!(skipped, verb)
    names = Rows.unpack(skipped)
    return nil if names.empty?

    Output.die("#{verb} skipped #{names.length} branch(es): #{names.join(", ")}\n" \
               "Deal with the branches warned about above, then re-run '#{PROG} #{verb}'.")
    nil
  end

  # Check `home` out again: the walk leaves HEAD on whichever branch it replayed last.
  def self.return_home!(home, verb)
    err = git_error("checkout #{sh(home)}")
    return nil if err.empty?

    Output.die("#{verb} completed, but returning to '#{home}' failed;\n" \
               "you are now on '#{current_branch_or_empty}'. Check out '#{home}' manually. #{git_says(err)}")
    nil
  end
end
