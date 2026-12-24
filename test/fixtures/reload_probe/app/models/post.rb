# frozen_string_literal: true

# Records when it is loaded, relative to the default modules' initializer, and its associations.
class Post
  ORDER << 'model_concerns'
  class << self
    def associations = @associations ||= []
    def has_many(name) = associations << name # rubocop:disable Naming/PredicatePrefix
  end
end
