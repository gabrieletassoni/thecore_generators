# frozen_string_literal: true

require 'test_helper'
require 'generators/thecore/trusted_publisher'

# What the author of a new RubyGems ATOM on GitHub registers before its first release.
module Thecore
  module Generators
    class TrustedPublisherTest < ActiveSupport::TestCase
      test 'GEN-086 the pending trusted publisher of a new RubyGems ATOM on GitHub, with the exact values' do
        text = TrustedPublisher.pending(gem_name: 'my_atom', url: 'https://github.com/Some-Org/my_atom/')

        assert_includes text, 'https://rubygems.org/profile/oidc/pending_trusted_publishers'
        ['gem name my_atom', 'repository owner Some-Org', 'repository name my_atom',
         'workflow repository gabrieletassoni/thecore', 'workflow file atom-ci.yml', 'no environment',
         'rubygems-owner', 'no API key'].each { |value| assert_includes text, value }
      end

      test 'GEN-086 a homepage that is not a GitHub repository names the repository in words' do
        text = TrustedPublisher.pending(gem_name: 'my_atom', url: 'https://example.com/my_atom')

        assert_includes text, "the owner and name of the ATOM's GitHub repository"
        assert_not_includes text, 'repository owner example.com'
      end
    end
  end
end
