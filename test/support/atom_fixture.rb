require "fileutils"

module AtomFixture
  ATOM_NAME = "sample_atom"

  # Absolute path to a simulated ATOM directory nested under the TestCase's
  # own (auto-cleaned) destination_root, mimicking vendor/submodules/<atom>/
  # in a real host app. Living under destination_root means
  # Rails::Generators::TestCase's own `prepare_destination` setup callback
  # (rm_rf + mkdir_p) wipes it clean before every test, same as everything
  # else the test writes — build_atom_fixture! recreates it fresh each time.
  def atom_dir
    File.join(destination_root, "vendor", "submodules", ATOM_NAME)
  end

  # A gemspec's presence makes the ATOM (hasGemspec in thecore_code_extension, and our Ruby port of
  # it); its thecore_ui_rails_admin dependency lets the action generators target it (GEN-035).
  def build_atom_fixture!
    FileUtils.mkdir_p(atom_dir)
    File.write(File.join(atom_dir, "#{ATOM_NAME}.gemspec"),
               %(Gem::Specification.new do |spec|\n  spec.add_dependency "thecore_ui_rails_admin", "~> 3.0"\nend\n))
  end
end
