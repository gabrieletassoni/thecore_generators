# frozen_string_literal: true

# Preloaded (RUBYOPT=-r<this file>) into a generator's process, and so into every Ruby process it
# starts (`rails plugin new`, `bundle exec rubocop`), to prove that generating needs no network: every
# TCP connection a Ruby process opens fails as if the network were unreachable, and is written to the file
# OFFLINE_LOG names, so that a test sees also the attempts a process swallowed.
require 'socket'

module Offline
  # The Socket and TCPSocket class methods that open a TCP connection.
  module Refuse
    def new(*args)
      Offline.refuse(args)
    end

    def open(*args)
      Offline.refuse(args)
    end

    def tcp(*args)
      Offline.refuse(args)
    end
  end

  def self.refuse(args)
    log = ENV.fetch('OFFLINE_LOG', nil)
    File.write(log, "#{args.first(2).join(':')} from #{$PROGRAM_NAME}\n", mode: 'a') if log
    raise Errno::ENETUNREACH, 'offline (thecore_generators test)'
  end
end

TCPSocket.singleton_class.prepend(Offline::Refuse)
Socket.singleton_class.prepend(Module.new { define_method(:tcp, Offline::Refuse.instance_method(:tcp)) })
