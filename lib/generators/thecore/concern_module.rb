# frozen_string_literal: true

require 'prism'
require 'active_support/core_ext/string/inflections'

module Thecore
  module Generators
    # The module of an inverse-association concern (AssociationWiring): `<Owner>Concern<Target>`, e.g.
    # `VehicleRegistryConcernVehicle`, where the owner is the ATOM's gem, or `MainApp` for a host app
    # whatever its name, so an app and its ATOMs can each extend the same model. `Concern` stands between
    # the two names, or `vehicle` + `RegistryPost` would read as `vehicle_registry` + `Post`.
    module ConcernModule
      # A host app's owner name, also its `main_app.model_concerns` initializer's.
      MAIN_APP = 'main_app'

      module_function

      def name_for(owner:, target:)
        "#{owner.gsub(/[^a-zA-Z0-9]+/, '_').camelize}Concern#{target.delete(':')}"
      end

      # The full name of the module whose `included do` block comes first in a concern file, or nil:
      # files written before 3.24.0 define `Concern<Target>`, and a person may have renamed it.
      def defined_in(source, node = Prism.parse(source).value, nesting = [])
        return nesting.join('::').presence if included_block?(node)

        nesting += [node.constant_path.slice] if node.is_a?(Prism::ModuleNode)
        node.compact_child_nodes.each do |child|
          name = defined_in(source, child, nesting)
          return name if name
        end
        nil
      end

      def included_block?(node)
        node.is_a?(Prism::CallNode) && node.name == :included && node.slice.match?(/\Aincluded do\n/)
      end
    end
  end
end
