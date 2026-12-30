# frozen_string_literal: true

require 'test_helper'
require 'generators/thecore/repo_files'
require 'open3'
require 'tmpdir'
require 'fileutils'
require 'json'

# The files a new Thecore repo gets from the gem (thecore_generators#57), shared by the App template
# and thecore:atom.
module Thecore
  module Generators
    class RepoFilesTest < ActiveSupport::TestCase
      setup { @tmp = Dir.mktmpdir }
      teardown { FileUtils.remove_entry(@tmp) }

      # The standard database.yml written into `rails_root`, rendered as Rails renders it (ERB, then
      # YAML) by a clean Ruby process started there, with no Rails loaded.
      def database_config(rails_root, env = {})
        FileUtils.mkdir_p(File.join(rails_root, 'config'))
        File.write(File.join(rails_root, 'config', 'database.yml'), RepoFiles.database_yml)
        script = "require 'erb'; require 'yaml'; require 'json'; " \
                 "print YAML.safe_load(ERB.new(File.read('config/database.yml')).result, aliases: true).to_json"
        stdout, stderr, status = Bundler.with_unbundled_env do
          Open3.capture3({ 'DATABASE_URL' => nil }.merge(env), Gem.ruby, '-e', script, chdir: rails_root)
        end
        assert status.success?, stderr
        JSON.parse(stdout)
      end

      def databases(rails_root)
        config = database_config(rails_root)
        [config.dig('development', 'database'), config.dig('test', 'database')]
      end

      test 'GEN-080 a gem line an installer repeats is dropped, whatever its quotes' do
        gemfile = %(gem "rails", "~> 8.1.4"\ngem "sassc-rails"\n\ngroup :test do\n  gem "capybara"\nend\n)

        assert_equal gemfile, RepoFiles.without_repeated_gems(%(#{gemfile}gem 'sassc-rails'\ngem "sassc-rails"\n))
        assert_equal gemfile, RepoFiles.without_repeated_gems(gemfile)
      end

      test 'GEN-080 a gem line with other options, in a group or commented out is kept' do
        gemfile = %(gem "a"\ngem "a", "~> 1.0"\n# gem "a"\n# gem "a"\ngroup :test do\n  gem "a"\nend\n)

        assert_equal gemfile, RepoFiles.without_repeated_gems(gemfile)
      end

      test 'GEN-050 an ATOM\'s CLAUDE.md lints with the installed rubocop, which its bundle doesn\'t have' do
        content = RepoFiles.atom_claude_md(gem_name: 'my_atom', summary: 'My ATOM', forge: 'github',
                                           gem_host: 'rubygems.org')

        assert_match(/^rubocop +# .*installed.*not in this bundle/, content)
        assert_no_match(/bundle exec rubocop/, content)
      end

      test 'GEN-078 the databases are named after the folder under apps/, atoms/ or worktrees/, dashes underscored' do
        assert_equal %w[my_app_dev my_app_test], databases(File.join(@tmp, 'ws', 'apps', 'my-app'))
        assert_equal %w[my_atom_dev my_atom_test], databases(File.join(@tmp, 'ws', 'atoms', 'my_atom', 'test', 'dummy'))
        assert_equal %w[my_app_42_fix_dev my_app_42_fix_test],
                     databases(File.join(@tmp, 'ws', 'worktrees', 'my-app-42-fix'))
      end

      test 'GEN-078 outside a Workspace the git work tree names them, else the Rails root itself' do
        repo = File.join(@tmp, 'ci', 'my-atom')
        FileUtils.mkdir_p(File.join(repo, '.git'))
        assert_equal %w[my_atom_dev my_atom_test], databases(File.join(repo, 'test', 'dummy'))

        assert_equal %w[lone_app_dev lone_app_test], databases(File.join(@tmp, 'lone-app'))
      end

      test 'GEN-078 PostgreSQL from the PG* variables everywhere, production only from DATABASE_URL' do
        url = 'postgres://user:secret@db.example:5432/my_app_production'
        config = database_config(File.join(@tmp, 'ws', 'apps', 'my_app'), 'DATABASE_URL' => url)

        assert_equal %w[postgresql] * 3, config.values_at('development', 'test', 'production').pluck('adapter')
        assert_equal url, config.dig('production', 'url')
        assert_nil config.dig('production', 'database')
        config.each_value do |section|
          assert_empty section.keys & %w[host port username password], 'expected the server from libpq\'s PG* variables'
        end
      end

      test 'GEN-077 a forge is github or gitlab, any case; anything else is no forge' do
        assert_equal 'github', RepoFiles.forge(' GitHub ')
        assert_equal 'gitlab', RepoFiles.forge('gitlab')
        assert_nil RepoFiles.forge('bitbucket')
        assert_nil RepoFiles.forge(nil)
        assert_raises(ArgumentError) { RepoFiles.app_ci(app_name: 'my_app', forge: 'bitbucket', licence: 'MIT') }
        assert_raises(ArgumentError) do
          RepoFiles.atom_ci(gem_name: 'my_atom', forge: 'bitbucket', gem_host: 'rubygems.org')
        end
        assert_raises(ArgumentError) { RepoFiles.app_ci_file('bitbucket') }
        assert_raises(ArgumentError) { RepoFiles.atom_ci_file(nil) }
      end

      # The line's publish job asks for id-token: write (trusted publishing, thecore_devcontainer#101):
      # GitHub refuses the whole run of a caller that grants less, whatever the publish target.
      test 'GEN-046 the GitHub caller grants the line id-token: write, for RubyGems and a private server' do
        %w[rubygems.org gems.example.com].each do |gem_host|
          files = RepoFiles.atom_ci(gem_name: 'my_atom', forge: 'github', gem_host: gem_host)
          workflow = YAML.safe_load(files.fetch('.github/workflows/gempush.yml'))

          assert_equal({ 'contents' => 'write', 'id-token' => 'write' }, workflow['permissions'], gem_host)
          assert_nil workflow['jobs']['atom-ci']['permissions'], 'expected the job to keep the workflow permissions'
        end
      end

      # RubyGems: trusted publishing, no stored key (thecore_devcontainer#108). A private gem server
      # keeps its own key.
      test 'GEN-046, GEN-086 the GitHub caller passes no secret for RubyGems, the server key for a private server' do
        rubygems = YAML.safe_load(RepoFiles.atom_ci(gem_name: 'my_atom', forge: 'github', gem_host: 'rubygems.org')
                                           .fetch('.github/workflows/gempush.yml'))
        assert_not rubygems['jobs']['atom-ci'].key?('secrets'), 'expected no secret for RubyGems'

        private_server = YAML.safe_load(RepoFiles.atom_ci(gem_name: 'my_atom', forge: 'github',
                                                          gem_host: 'gems.example.com')
                                                 .fetch('.github/workflows/gempush.yml'))
        assert_equal({ 'RUBYGEMS_AUTH_TOKEN' => '${{ secrets.GEMS_REPO_CREDENTIALS }}' },
                     private_server['jobs']['atom-ci']['secrets'])
      end

      test 'GEN-078 the gem ships every file RepoFiles writes' do
        spec = Gem::Specification.load(File.expand_path('../../../thecore_generators.gemspec', __dir__))
        Dir.children(RepoFiles::TEMPLATES).each do |name|
          assert_includes spec.files, "lib/generators/thecore/repo_files/#{name}"
        end
      end
    end
  end
end
