# frozen_string_literal: true

module Thecore
  module Generators
    # Turns a Ruby file that defines one class or module into the form the ATOM CI line's cops want, the one
    # `rubocop -A` can't write by itself: a documentation comment, and nested modules under it instead of
    # `class Admin::Widget`. Pure text in, text out.
    module LintReady
      MAGIC_COMMENT = '# frozen_string_literal: true'
      DEFINITION = /^(?:class|module) (?<name>[A-Z][\w:]*)/

      module_function

      # Written by this module, or by a person: not Rails' own template.
      def done?(source)
        source.start_with?(MAGIC_COMMENT)
      end

      # Whether a model file defines a class, not only a namespace.
      def class_file?(source)
        source[/^(class|module) /, 1] == 'class' || source.match?(/^  class \S+ < /)
      end

      # `compact` keeps `Admin::Widget` in one line, for an `Admin` that is a class.
      def format(source, comment:, compact: false)
        source = source.gsub(/"([\w ]*)"/, "'\\1'").gsub(/^((?: *include \S+\n)+)(?! *(?:end|include)\b|\n)/, "\\1\n")
        start = source.index(DEFINITION)
        return "#{MAGIC_COMMENT}\n\n#{source}" unless start

        requires = source[0...start]
        "#{MAGIC_COMMENT}\n\n#{requires}#{nest(source[start..], comment, compact)}"
      end

      def nest(definition, comment, compact)
        full_name = definition[DEFINITION, :name]
        *namespaces, name = compact ? [full_name] : full_name.split('::')
        definition = "#{"# #{comment}\n" if comment}#{definition.sub(full_name, name)}"
        namespaces.reverse.inject(definition) do |inner, namespace|
          "module #{namespace}\n#{inner.gsub(/^(?=.)/, '  ')}end\n"
        end
      end
    end
  end
end
