# frozen_string_literal: true

module Thecore
  module Generators
    # Extended by every thecore generator class (thecore_generators#32, GEN-009/027/036): a guard's
    # Thor::Error is printed by Thor as before, then the process exits 1. Rails generators keep
    # Thor's `exit_on_failure? == false`, which made every refused run look successful to callers
    # that check the exit status (the VS Code extension's commands, scripts).
    module ExitOnFailure
      def exit_on_failure?
        true
      end
    end
  end
end
