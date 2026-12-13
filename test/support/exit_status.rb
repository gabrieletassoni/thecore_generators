# frozen_string_literal: true

require 'stringio'
require 'active_support/testing/stream'

# Runs a generator the way `bin/rails generate` does (`Klass.start`, no `debug:`), so a guard's
# Thor::Error goes through Thor's own handling: printed on stderr, then `exit(false)` when the
# class's `exit_on_failure?` is true. Returns [exit status, stderr].
module ExitStatus
  include ActiveSupport::Testing::Stream

  def start_and_capture_exit(klass, args, **config)
    original_stderr = $stderr
    $stderr = StringIO.new
    error = assert_raises(SystemExit, "expected #{klass} to exit") do
      capture(:stdout) { klass.start(args, **config) }
    end
    [error.status, $stderr.string]
  ensure
    $stderr = original_stderr
  end
end
