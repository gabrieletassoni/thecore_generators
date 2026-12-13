# frozen_string_literal: true

require 'test_helper'
require 'fileutils'
require 'generators/thecore/root_action/root_action_generator'
require 'generators/thecore/member_action/member_action_generator'

# The locale entries the action generators write (GEN-028..GEN-033, #37, #38).
module Thecore
  module Generators
    class ActionLocaleEntriesTest < Rails::Generators::TestCase
      tests Thecore::Generators::RootActionGenerator
      destination File.expand_path('../../../tmp/generator_test/action_locale_entries', __dir__)

      setup :prepare_destination

      def write_locale(name, content)
        path = File.join(destination_root, 'config', 'locales', name)
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, content)
        path
      end

      def locale_data(name)
        YAML.safe_load_file(File.join(destination_root, 'config', 'locales', name))
      end

      ENTRY = { 'menu' => 'Hello World', 'title' => 'Hello World', 'breadcrumb' => 'Hello World' }.freeze

      test 'GEN-029 with no locale file, en.yml and it.yml are created with the entry' do
        run_generator ['hello_world']

        assert_equal({ 'en' => { 'admin' => { 'actions' => { 'hello_world' => ENTRY } } } }, locale_data('en.yml'))
        assert_equal({ 'it' => { 'admin' => { 'actions' => { 'hello_world' => ENTRY } } } }, locale_data('it.yml'))
      end

      test "GEN-029 the entry goes under the file's locale key, whatever the file name" do
        write_locale('devise.en.yml', { 'en' => { 'devise' => { 'sign_in' => 'Sign in' } } }.to_yaml)
        write_locale('fr.yml', "fr:\n")

        run_generator ['hello_world']

        assert_no_file 'config/locales/en.yml'
        assert_no_file 'config/locales/it.yml'
        assert_equal 'Sign in', locale_data('devise.en.yml')['en']['devise']['sign_in']
        assert_equal ENTRY, locale_data('devise.en.yml')['en']['admin']['actions']['hello_world']
        assert_equal ENTRY, locale_data('fr.yml')['fr']['admin']['actions']['hello_world']
      end

      test 'GEN-028 re-running leaves every locale file byte-identical' do
        run_generator ['hello_world']
        before = %w[en.yml it.yml].index_with { |f| File.read(File.join(destination_root, 'config/locales', f)) }

        output = run_generator ['hello_world']

        before.each do |file, content|
          assert_equal content, File.read(File.join(destination_root, 'config/locales', file))
        end
        assert_no_match(/reformatted/, output)
      end

      test 'GEN-031 a file holding the entry stays byte-identical, a rewritten one is reported as reformatted' do
        held = "# Our translations\nit:\n  admin:\n    actions:\n      hello_world:\n        " \
               "menu: \"Ciao Mondo\" # custom\n"
        write_locale('it.yml', held)
        write_locale('en.yml', "# English\nen:\n  hello: \"Hello world\"\n")

        output = run_generator ['hello_world']

        assert_equal held, File.read(File.join(destination_root, 'config/locales/it.yml'))
        assert_equal "---\nen:\n  hello: Hello world\n  admin:\n    actions:\n      hello_world:\n        " \
                     "menu: Hello World\n        title: Hello World\n        breadcrumb: Hello World\n",
                     File.read(File.join(destination_root, 'config/locales/en.yml'))
        assert_match(%r{reformatted\s+config/locales/en\.yml: rewritten as plain YAML \(comments, quoting and layout},
                     output)
        assert_no_match(%r{reformatted\s+config/locales/it\.yml}, output)
      end

      test 'GEN-032 a multi-locale file gets the entry under each locale; a file without a locale is skipped' do
        write_locale('multi.yml', "en:\n  a: 1\nit:\n  a: 2\n")
        write_locale('empty.yml', '')
        write_locale('pt-BR.yml', '')
        write_locale('settings.yml', "defaults:\n  x: 1\n")

        output = run_generator ['hello_world']

        data = locale_data('multi.yml')
        assert_equal %w[en it], data.keys
        assert_equal ENTRY, data['en']['admin']['actions']['hello_world']
        assert_equal ENTRY, data['it']['admin']['actions']['hello_world']
        assert_equal '', File.read(File.join(destination_root, 'config/locales/empty.yml'))
        assert_equal ENTRY, locale_data('pt-BR.yml')['pt-BR']['admin']['actions']['hello_world']
        assert_equal "defaults:\n  x: 1\n", File.read(File.join(destination_root, 'config/locales/settings.yml'))
        assert_match(
          %r{skip\s+config/locales/empty\.yml: no locale key, and its name is not a locale: add the entry by hand},
          output
        )
        assert_match(%r{skip\s+config/locales/settings\.yml: no locale key}, output)
      end

      test 'GEN-033 a locale file with an alias or a date is skipped with a status line and the run goes on' do
        aliased = "it:\n  hello: &h \"Ciao\"\n  hi: *h\n"
        dated = "en:\n  d: 2026-01-01\n"
        write_locale('it.yml', aliased)
        write_locale('en.yml', dated)
        write_locale('fr.yml', "fr:\n")

        output = capture(:stdout) do
          Thecore::Generators::MemberActionGenerator.start(['do_it'], destination_root: destination_root)
        end

        assert_file 'config/member_actions/do_it.rb'
        assert_equal aliased, File.read(File.join(destination_root, 'config/locales/it.yml'))
        assert_equal dated, File.read(File.join(destination_root, 'config/locales/en.yml'))
        assert_equal 'Do It', locale_data('fr.yml')['fr']['admin']['actions']['do_it']['menu']
        assert_match(%r{skip\s+config/locales/it\.yml can't be loaded as plain YAML \(Psych::AliasesNotEnabled\)},
                     output)
        assert_match(%r{skip\s+config/locales/en\.yml can't be loaded as plain YAML \(Psych::DisallowedClass\)}, output)
      end
    end
  end
end
