module Api
  class CustomActionDispatcher
    # Dispatch a custom action if the request signals one.
    # Returns false if this is not a custom action call.
    # Returns [true, body, status] when dispatched.
    # Raises ActionController::RoutingError ("Not found", a 404) if the action name is present but
    # not found (MDA-063).
    def self.call(model, params, request)
      custom_action = name(params, request)
      return false unless custom_action

      params[:request_url] = request.url
      params[:remote_ip] = request.remote_ip
      params[:request_verb] = request.request_method
      params[:request_id] = request.request_id
      params[:token] = extract_bearer(request)

      Rails.logger.debug("CustomActionDispatcher: #{custom_action} on #{model}")

      if model.respond_to?("custom_action_#{custom_action}")
        body, status = model.send("custom_action_#{custom_action}", params)
      elsif endpoint_action?(model, custom_action)
        body, status = "Endpoints::#{model}".constantize.new(custom_action, params).result
      else
        raise ActionController::RoutingError, "Not found"
      end

      [true, body, status]
    end

    # The action a request names: `?do=<name>`, or `?do=<name>-<token>` (the documented form of
    # machine clients, e.g. RFID readers: the token after the first dash is read by
    # thecore-example-overrides' AuthorizeMachine2Machine, an action name never has a dash), or the
    # :action_name of a /custom_action/ path. nil when it names none.
    def self.name(params, request)
      if params[:do].present?
        params[:do].to_s.split("-", 2).first
      elsif request.url.include?("/custom_action/")
        params[:action_name]
      end
    end

    # Whether +model+ serves the custom action +name+, by the same rule #call dispatches with:
    # a custom_action_<name> class method, or the instance method of an Endpoints::<model> class.
    def self.action?(model, name)
      return false if model.nil? || name.blank?

      model.respond_to?("custom_action_#{name}") || endpoint_action?(model, name)
    end

    def self.endpoint_action?(model, name)
      endpoint = "Endpoints::#{model}".safe_constantize
      endpoint.is_a?(Class) && endpoint < NonCrudEndpoints && endpoint.action?(name)
    end
    private_class_method :endpoint_action?

    def self.extract_bearer(request)
      pattern = /^Bearer /
      header = request.headers["Authorization"]
      header.gsub(pattern, "") if header&.match(pattern)
    end
    private_class_method :extract_bearer
  end
end
