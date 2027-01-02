module Api
  class ModelResolver
    class NotFound < StandardError; end

    # The model of a request: from its route's :ctrl or :path, else the controller's path or name. Never
    # from the merged parameters, where a client could name another model than the path's (MDA-166).
    # Returns nil when no class can be resolved (info/utility controllers use this path).
    # Raises NotFound when a class is resolved but is not a concrete ActiveRecord model.
    #
    # The names come from the request path, so a resolved class is only ever inspected, never
    # instantiated: checking a model with `.new` used to run the constructor of any class the
    # path named (GET /api/v2/tempfiles created a file on the server).
    def self.for_request(request, controller_path, controller_name)
      route = request.path_parameters
      model = [
        route[:ctrl],
        route[:path].to_s.split("/").first,
        controller_path,
        controller_name
      ].lazy.filter_map { |name| name.to_s.classify.safe_constantize }.first
      raise NotFound if model && !model?(model)

      model
    end

    def self.model?(klass)
      klass.is_a?(Class) && klass < ActiveRecord::Base && !klass.abstract_class?
    end
    private_class_method :model?
  end
end
