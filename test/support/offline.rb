# frozen_string_literal: true

# Preloaded (RUBYOPT=-r<this file>) into a generator's process, and so into every Ruby process it
# starts (`rails plugin new`, `bundle exec rubocop`), to prove that generating needs no network: every
# TCP connection a Ruby process opens fails as if the network were unreachable.
require 'socket'

module Offline
  # The Socket and TCPSocket class methods that open a TCP connection.
  module Refuse
    def new(*)
      raise Errno::ENETUNREACH, 'offline (thecore_generators test)'
    end

    def open(*)
      raise Errno::ENETUNREACH, 'offline (thecore_generators test)'
    end

    def tcp(*)
      raise Errno::ENETUNREACH, 'offline (thecore_generators test)'
    end
  end
end

TCPSocket.singleton_class.prepend(Offline::Refuse)
Socket.singleton_class.prepend(Module.new { define_method(:tcp, Offline::Refuse.instance_method(:tcp)) })
