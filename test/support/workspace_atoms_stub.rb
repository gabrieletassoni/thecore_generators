# frozen_string_literal: true

require 'generators/thecore/workspace_context'

# test/dummy, the app the check_practices tests run in, is not in a Thecore Workspace: its ATOMs live
# in a stand-in Workspace `atoms/` folder (ATOMS_ROOT, under this repo's tmp/), which
# `WorkspaceContext.atoms_dir` answers for the duration of each test.
module WorkspaceAtomsStub
  WORKSPACE_ATOMS = File.expand_path('../../tmp/check_practices_workspace/atoms', __dir__)

  def self.included(base)
    base.const_set(:DUMMY_ROOT, Rails.root) unless base.const_defined?(:DUMMY_ROOT)
    base.const_set(:ATOMS_ROOT, WORKSPACE_ATOMS) unless base.const_defined?(:ATOMS_ROOT)
    base.setup { stub_workspace_atoms! }
    base.teardown { restore_workspace_atoms! }
  end

  def stub_workspace_atoms!
    context = Thecore::Generators::WorkspaceContext
    @original_atoms_dir = context.method(:atoms_dir)
    replace_atoms_dir(context) { |_app_root| WORKSPACE_ATOMS }
  end

  def restore_workspace_atoms!
    replace_atoms_dir(Thecore::Generators::WorkspaceContext, @original_atoms_dir)
  end

  # Removes the current definition first, so Ruby does not warn about a redefined method.
  def replace_atoms_dir(context, method = nil, &)
    context.singleton_class.send(:remove_method, :atoms_dir)
    context.define_singleton_method(:atoms_dir, method || proc(&))
  end

  # Absolute path of a fixture: under the stand-in Workspace for `atoms/...`, else under test/dummy.
  def fixture_path(relative_path)
    if relative_path.start_with?('atoms/')
      File.join(File.dirname(WORKSPACE_ATOMS), relative_path)
    else
      File.join(self.class::DUMMY_ROOT, relative_path)
    end
  end
end
