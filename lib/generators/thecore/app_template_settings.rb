# frozen_string_literal: true

require_relative 'repo_files'

module Thecore
  module Generators
    # The App template's switches (lib/templates/app_template.rb), read from its environment before it
    # writes anything (thecore_generators#23/#47/#57). Each returns the value, nil when the template
    # has to ask (interactive, unset), or raises Error with the message the template aborts with.
    module AppTemplateSettings
      # A switch with a value the template can't use.
      class Error < StandardError; end

      module_function

      # THECORE_APP_TEMPLATE_NON_INTERACTIVE: any non-blank value. Explicit only, never guessed from a
      # missing TTY: `rails new` runs the template with a pipe for stdin also when a person answers.
      def non_interactive?(env)
        !env['THECORE_APP_TEMPLATE_NON_INTERACTIVE'].to_s.strip.empty?
      end

      # THECORE_APP_TEMPLATE_RUN_INSTALLERS, `true` or `false` (any case): whether the installer chain
      # runs. Required non-interactively; interactively nil, so the template asks.
      def run_installers(env)
        return nil unless non_interactive?(env)

        raw = env['THECORE_APP_TEMPLATE_RUN_INSTALLERS']
        if raw.to_s.strip.empty?
          raise Error, 'THECORE_APP_TEMPLATE_NON_INTERACTIVE is set but THECORE_APP_TEMPLATE_RUN_INSTALLERS ' \
                       'is not -- set it to "true" or "false" to say whether the installer chain ' \
                       '(devise/rails_admin/active_storage/action_text/action_mailbox/erd/thecore_backend_commons/' \
                       'thecore_background_jobs) should run.'
        end
        return raw.strip.casecmp?('true') if %w[true false].include?(raw.strip.downcase)

        raise Error, "THECORE_APP_TEMPLATE_RUN_INSTALLERS must be \"true\" or \"false\", got #{raw.inspect}."
      end

      # THECORE_APP_TEMPLATE_FORGE, github or gitlab: the forge whose CI the app gets. Required
      # non-interactively; interactively nil when unset, so the template asks.
      def forge(env)
        raw = env['THECORE_APP_TEMPLATE_FORGE']
        forge = RepoFiles.forge(raw)
        return forge if forge

        unless raw.to_s.strip.empty?
          raise Error, "THECORE_APP_TEMPLATE_FORGE must be one of #{RepoFiles::FORGES.join(', ')}, got #{raw.inspect}."
        end
        return nil unless non_interactive?(env)

        raise Error, 'THECORE_APP_TEMPLATE_NON_INTERACTIVE is set but THECORE_APP_TEMPLATE_FORGE is not -- set it to ' \
                     "#{RepoFiles::FORGES.map(&:inspect).join(' or ')} to say which forge's CI the app gets."
      end

      # THECORE_APP_TEMPLATE_LICENCE, the app's own licence: an SPDX id or expression, or `proprietary`
      # for a first-party app that isn't public (RepoFiles::PROPRIETARY_LICENCE, as an ATOM on a private
      # gem server). Its SBOM declares it and the ATOM CI line's licence gate checks it. Required
      # non-interactively, never a silent MIT; interactively nil when unset, so the template asks.
      def licence(env)
        raw = env['THECORE_APP_TEMPLATE_LICENCE']
        licence = RepoFiles.licence(raw)
        return licence if licence

        unless raw.to_s.strip.empty?
          raise Error, 'THECORE_APP_TEMPLATE_LICENCE must be an SPDX licence id or expression, or "proprietary", ' \
                       "got #{raw.inspect}."
        end
        return nil unless non_interactive?(env)

        raise Error, 'THECORE_APP_TEMPLATE_NON_INTERACTIVE is set but THECORE_APP_TEMPLATE_LICENCE is not -- set it ' \
                     'to the SPDX id of the app\'s licence (e.g. "MIT" for a public app) or to "proprietary".'
      end
    end
  end
end
