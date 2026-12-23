require "fileutils"

module AtomFixture
  ATOM_NAME = "sample_atom"

  # Absolute path to a simulated ATOM of the Thecore Workspace the TestCase's destination_root (a host
  # app at <workspace>/apps/host) belongs to: <workspace>/atoms/sample_atom, as in a real Workspace.
  # It sits outside destination_root, so prepare_destination doesn't wipe it: build_atom_fixture!
  # recreates it fresh each time.
  def atom_dir
    File.join(File.dirname(destination_root, 2), "atoms", ATOM_NAME)
  end

  # A gemspec's presence makes the ATOM (hasGemspec in thecore_code_extension, and our Ruby port of
  # it); its thecore_ui_rails_admin dependency lets the action generators target it (GEN-035).
  def build_atom_fixture!
    FileUtils.rm_rf(atom_dir)
    FileUtils.mkdir_p(atom_dir)
    File.write(File.join(atom_dir, "#{ATOM_NAME}.gemspec"),
               %(Gem::Specification.new do |spec|\n  spec.add_dependency "thecore_ui_rails_admin", "~> 3.0"\nend\n))
  end
end
