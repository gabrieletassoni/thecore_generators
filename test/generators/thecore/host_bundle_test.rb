# frozen_string_literal: true

require 'test_helper'
require 'generators/thecore/host_bundle'
require 'tmpdir'
require 'fileutils'

# Which of the Workspace's ATOMs a host app uses, from its lock.
module Thecore
  module Generators
    class HostBundleTest < ActiveSupport::TestCase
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

      test 'GEN-055 while an ATOM is linked, the lock of thecore-workspace link counts' do
        write_lock('Gemfile.lock', "GEM\n  remote: https://rubygems.org/\n  specs:\n    rake (13.0.0)\n")
        write_lock('Gemfile.workspace.lock', "PATH\n  remote: ../../atoms/my-atom\n  specs:\n    my_atom (0.1.0)\n")

        assert_equal [@atom], HostBundle.atom_dirs(@host)
      end
    end
  end
end
