# frozen_string_literal: true

require 'yaml'

module Thecore
  module Generators
    # How the action generators and check_practices read `config/locales/*.yml` for the
    # `<locale>.admin.actions.<name>` entries (thecore_generators#37, #38): only plain YAML
    # (`YAML.safe_load`: no aliases, no dates), and only under top-level keys that are locales.
    module LocaleFiles
      # A locale code (`en`, `it`, `pt-BR`, `zh_CN`); `I18n.available_locales` adds the app's own.
      LOCALE_CODE = /\A[a-z]{2}(?:[-_][A-Za-z]{2,4})?\z/

      module_function

      # The parsed file ({} when empty). Raises Psych::Exception (Psych::AliasesNotEnabled,
      # Psych::DisallowedClass, Psych::SyntaxError) when the file isn't plain YAML.
      def load(text)
        YAML.safe_load(text) || {}
      end

      def locale?(key)
        key = key.to_s
        return true if key.match?(LOCALE_CODE)

        defined?(I18n) && I18n.available_locales.map(&:to_s).include?(key)
      end

      # The locales whose entries the file holds: its top-level keys that are locales or, for an
      # empty file, the locale its name ends with (`en.yml`, `devise.en.yml` -> `en`), if any.
      def locales_of(data, file_name)
        return data.keys.map(&:to_s).select { |key| locale?(key) } if data.is_a?(Hash) && data.any?
        return [] unless data.is_a?(Hash)

        name_locale = File.basename(file_name, '.yml').split('.').last
        locale?(name_locale) ? [name_locale] : []
      end

      def entry?(data, locale, action_name)
        node = data.is_a?(Hash) ? data[locale] : nil
        %w[admin actions].each { |key| node = node.is_a?(Hash) ? node[key] : nil }
        node.is_a?(Hash) && node.key?(action_name)
      end
    end
  end
end
