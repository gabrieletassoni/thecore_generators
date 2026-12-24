# frozen_string_literal: true

require 'test_helper'
require 'generators/thecore/line_rubocop'
require 'net/http'
require 'yaml'

# The lint files of a new repo and the config of its offline autocorrect (thecore_generators#57).
module Thecore
  module Generators
    class LineRubocopTest < ActiveSupport::TestCase
      test 'GEN-047 the gem\'s copy of the line\'s rubocop base has the line\'s cops' do
        url = "#{RepoFiles::ATOM_CI_RAW}/ci/rubocop.yml"
        response = Net::HTTP.get_response(URI(url))
        assert_kind_of Net::HTTPSuccess, response, "fetching #{url} failed"

        assert_equal YAML.safe_load(response.body), YAML.safe_load_file(LineRubocop::BASE),
                     'copy the line\'s ci/rubocop.yml into repo_files/line_rubocop.yml'
      end

      test 'GEN-049 the autocorrect config is the generated one, with the base read from the gem' do
        [:app, :atom].each do |kind|
          LineRubocop.autocorrect(kind) do |arguments|
            path = arguments[/\A-A --format quiet --config (\S+)\z/, 1]
            generated = YAML.safe_load(LineRubocop.files(kind).fetch('.rubocop.yml'))

            assert_equal generated.merge('inherit_from' => [LineRubocop::BASE]), YAML.safe_load_file(path)
            assert_not File.basename(path).start_with?('.rubocop'), 'its Exclude paths must follow the cwd'
          end
        end
      end
    end
  end
end
