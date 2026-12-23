# frozen_string_literal: true

# Records when it is loaded, relative to the default modules' initializer.
class Post
  ORDER << 'model_concerns'
  def self.has_many(*) = nil # rubocop:disable Naming/PredicatePrefix
end
