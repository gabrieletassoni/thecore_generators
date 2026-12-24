# frozen_string_literal: true

require 'test_helper'
require 'generators/thecore/host_bundle'
require 'tmpdir'
require 'fileutils'
require 'open3'

# Which of the Workspace's ATOMs a host app uses, from its lock.
module Thecore
  module Generators
    class HostBundleTest < ActiveSupport::TestCase
      PATH_AND_GIT_LOCK = <<~LOCK
        GIT
          remote: https://github.com/example/tools.git
          revision: 0123456789012345678901234567890123456789
          specs:
            tools (1.2.0)

        PATH
          remote: ../../atoms/my-atom
          glob: *.gemspec
          specs:
            my_atom (3.1.0)
              rake

        GEM
          remote: https://rubygems.org/
          specs:
            rake (13.0.0)

        PLATFORMS
          ruby

        DEPENDENCIES
          my_atom!
          rake
          tools!
      LOCK

      setup do
        @tmp = Dir.mktmpdir
        @host = File.join(@tmp, 'apps', 'host_app')
        @atom = File.join(@tmp, 'atoms', 'my-atom')
        FileUtils.mkdir_p([@host, @atom])
        FileUtils.touch(File.join(@atom, 'my_atom.gemspec'))
      end

      teardown { FileUtils.remove_entry(@tmp) }

      def write_lock(name, source)
        File.write(File.join(@host, name), source)
      end

      test 'GEN-055 the ATOMs of the app are the ones its lock resolves, by gem name' do
        assert_equal [], HostBundle.atom_dirs(@host), 'expected none without a lock'

        write_lock('Gemfile.lock', "GEM\n  remote: https://rubygems.org/\n  specs:\n    rake (13.0.0)\n")
        assert_equal [], HostBundle.atom_dirs(@host)

        write_lock('Gemfile.lock', "GEM\n  remote: https://rubygems.org/\n  specs:\n    my_atom (1.0.0)\n      rake\n")
        assert_equal [@atom], HostBundle.atom_dirs(@host)
        assert_equal({ 'my_atom' => ['rake'] }, HostBundle.gems(@host))
      end

      # thecore-atom runs in the Workspace's atoms/, outside every bundle, where Bundler can't place a path gem.
      test 'GEN-039 a lock with path and git gems is read from outside any bundle' do
        write_lock('Gemfile.lock', PATH_AND_GIT_LOCK)
        script = 'require "generators/thecore/host_bundle"; ' \
                 'print Thecore::Generators::HostBundle.specs(ARGV.first).map(&:to_s)'
        out, status = Bundler.with_unbundled_env do
          Open3.capture2e(Gem.ruby, '-rthor', '-I', File.expand_path('../../../lib', __dir__), '-e', script,
                          File.join(@host, 'Gemfile.lock'), chdir: @tmp)
        end

        assert status.success?, out
        assert_equal '["my_atom (3.1.0)", "rake (13.0.0)", "tools (1.2.0)"]', out
        assert_equal ['rake'], HostBundle.gems(@host).fetch('my_atom')
      end

      test 'GEN-055 while an ATOM is linked, the lock of thecore-workspace link counts' do
        write_lock('Gemfile.lock', "GEM\n  remote: https://rubygems.org/\n  specs:\n    rake (13.0.0)\n")
        write_lock('Gemfile.workspace.lock', "PATH\n  remote: ../../atoms/my-atom\n  specs:\n    my_atom (0.1.0)\n")

        assert_equal [@atom], HostBundle.atom_dirs(@host)
      end
    end
  end
end
