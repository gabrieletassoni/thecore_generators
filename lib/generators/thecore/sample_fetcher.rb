require "open-uri"

module Thecore
  module Generators
    # Reads one file of thecore's samples/ directory for AtomGenerator (its CLAUDE.md), through one
    # overridable point: ENV["THECORE_SAMPLES_SOURCE"], resolved on every call, defaulting to the raw
    # GitHub URL of thecore's samples/ on `master`. An http(s) value is fetched with open-uri;
    # anything else is a local directory (this gem's tests point it at a fixture, so the suite runs
    # offline). A blank value means the default; a trailing `/` is dropped.
    #
    # The content is read into memory, never written here (thecore_generators#41): AtomGenerator
    # reads it before `rails plugin new`, so a failure aborts (Kernel#abort, exit 1, naming the
    # file, the source and the error) before anything is written.
    #
    # The App template (lib/templates/app_template.rb) keeps its own copy of this logic: it runs
    # standalone through `rails new -m <URL>`, before any app exists to bundle this gem, so it can't
    # require this file. It fetches from a thecore tag it pins (thecore_generators#46).
    module SampleFetcher
      DEFAULT_SOURCE = "https://raw.githubusercontent.com/gabrieletassoni/thecore/master/samples".freeze

      module_function

      def read_thecore_sample(actor, relative_path, label:)
        source = samples_source
        if source.start_with?("http://", "https://")
          URI.open("#{source}/#{relative_path}", &:read) # rubocop:disable Security/Open
        else
          File.read(File.join(source, relative_path))
        end
      rescue StandardError => e
        actor.send(:abort, "Failed to fetch #{relative_path} from #{source} (#{e.class}: #{e.message}) " \
          "-- aborting #{label}. Set THECORE_SAMPLES_SOURCE to override the source.")
      end

      def samples_source
        source = ENV["THECORE_SAMPLES_SOURCE"]
        source = DEFAULT_SOURCE if source.nil? || source.empty?
        source.chomp("/")
      end
    end
  end
end
