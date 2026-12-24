# frozen_string_literal: true

module Thecore
  module Generators
    # Rails' fixture of a new model refers to the records `one` and `two` of each model it references. When
    # no fixture here defines them, typically because that model is an ATOM's, `fixtures :all` stops every
    # test with "Foreign key violations found in your fixture data" (GEN-085). The records are then
    # commented out, saying what they need: neither a made-up record of the other model, whose required
    # columns aren't known here, nor a blank reference, which the column refuses, would load.
    module UnresolvedFixture
      RECORDS = %w[one two].freeze

      private

      def comment_out_unresolved_fixture(path)
        full_path = File.join(destination_root, path)
        return unless behavior == :invoke && File.exist?(full_path)

        missing = unresolved_references(path)
        return if missing.empty?

        create_file(path, commented_out(File.read(full_path), missing), force: true, verbose: false)
        say_status :fixture, "#{path}: records commented out, #{missing.values.join(' and ')} must define " \
                             "`#{RECORDS.join('` and `')}` first", :yellow
      end

      # { reference name => the fixture file that should define its records }, without the resolved ones. A
      # polymorphic reference has no foreign key.
      def unresolved_references(own_path)
        references = attributes.select { |attribute| attribute.reference? && !attribute.polymorphic? }
        files = references.to_h do |attribute|
          [attribute.name, "test/fixtures/#{attribute.singular_name.pluralize}.yml"]
        end
        files.reject { |_name, file| file == own_path || defines_records?(File.join(destination_root, file)) }
      end

      def defines_records?(full_path)
        return false unless File.exist?(full_path)

        content = File.read(full_path)
        RECORDS.all? { |record| content.match?(/^#{record}:/) }
      end

      def commented_out(content, missing)
        header, records = content.split(/^(?=one:)/, 2)
        "#{header}#{<<~YAML}#{records.to_s.gsub(/^(?=.)/, '# ')}"
          # No records yet: these refer to the records `#{RECORDS.join('` and `')}` of #{missing.keys.join(', ')}, which no fixture here
          # defines, and a missing one makes every test fail ("Foreign key violations found in your fixture
          # data"). Define them in #{missing.values.join(' and ')}, then uncomment these.
          #
        YAML
      end
    end
  end
end
