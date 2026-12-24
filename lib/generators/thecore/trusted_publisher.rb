# frozen_string_literal: true

require 'generators/thecore/repo_files'

module Thecore
  module Generators
    # RubyGems trusted publishing of a new ATOM on GitHub (thecore_devcontainer#108): the ATOM CI line's
    # publish job proves the workflow's identity to RubyGems, so no API key is stored anywhere. Before
    # the gem's first release its author registers a pending trusted publisher and names the account
    # that will own the gem as the caller's rubygems-owner (RubyGems creates a new gem only for one).
    module TrustedPublisher
      PENDING_PAGE = 'https://rubygems.org/profile/oidc/pending_trusted_publishers'
      GITHUB_REPO = %r{\Ahttps?://(?:www\.)?github\.com/([^/]+)/([^/]+?)(?:\.git)?/?\z}i

      module_function

      # What to register, with the exact values; the repository comes from the homepage URL when it is
      # a GitHub repository's.
      def pending(gem_name:, url:)
        'Its gem is published on RubyGems through trusted publishing: no API key is stored anywhere. ' \
          "Before its first release, register a GitHub Actions pending trusted publisher on #{PENDING_PAGE}: " \
          "gem name #{gem_name}, #{repository(url)}, workflow repository #{RepoFiles::LINE_REPO}, " \
          'workflow file atom-ci.yml, no environment. ' \
          'Then put the ID that page shows for your account as `rubygems-owner: "<ID>"` under `with:` ' \
          "in #{RepoFiles.atom_ci_file('github')}: RubyGems creates a new gem only for a named owner."
      end

      def repository(url)
        owner, name = url.to_s.match(GITHUB_REPO)&.captures
        return "the owner and name of the ATOM's GitHub repository" unless owner

        "repository owner #{owner}, repository name #{name}"
      end
    end
  end
end
