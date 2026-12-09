require "active_support/core_ext/class/attribute_accessors"

class NonCrudEndpoints
  attr_accessor :result
  cattr_accessor :definitions
  self.definitions = {}

  # Registry of actions that do not require authentication.
  # Populated by subclasses via `self.public_action :action_name`.
  # Used by CustomActionDispatcher and ApplicationController to skip
  # authenticate_request for these endpoints.
  cattr_accessor :public_action_registry
  self.public_action_registry = {}

  def self.public_action(action_name)
    public_action_registry[name] ||= []
    public_action_registry[name] << action_name.to_sym
  end

  def self.public_action?(model_name, action_name)
    registry = public_action_registry["Endpoints::#{model_name}"] || []
    registry.include?(action_name.to_sym)
  end

  # Actions of a non-User API subject (Api::SubjectSession, model_driven_api#11), by endpoint
  # class name. A subject action skips the User's JWT and CanCan like a public action, but runs
  # only with a valid subject session token: the controller answers 401 without one, passes the
  # subject id as params[Api::SubjectSession.id_param] and renews the token in the Token header.
  cattr_accessor :subject_action_registry
  self.subject_action_registry = {}

  # Public actions that start a subject session (e.g. an OTP exchange): like every subject
  # action they carry Access-Control-Allow-Headers, and they hand the token out by setting
  # params[:response_headers] = { "Token" => Api::SubjectSession.issue(subject) }.
  cattr_accessor :subject_login_action_registry
  self.subject_login_action_registry = {}

  def self.subject_action(action_name)
    public_action action_name
    (subject_action_registry[name] ||= []) << action_name.to_sym
  end

  def self.subject_login_action(action_name)
    public_action action_name
    (subject_login_action_registry[name] ||= []) << action_name.to_sym
  end

  def self.subject_action?(model_name, action_name)
    (subject_action_registry["Endpoints::#{model_name}"] || []).include?(action_name.to_sym)
  end

  def self.subject_login_action?(model_name, action_name)
    (subject_login_action_registry["Endpoints::#{model_name}"] || []).include?(action_name.to_sym)
  end

  # Undoes subject_action, subject_login_action and public_action for +action_name+ of this
  # endpoint, for tests that declare an action of their own.
  def self.forget_subject_action(action_name)
    [subject_action_registry, subject_login_action_registry, public_action_registry].each do |registry|
      registry[name]&.delete(action_name.to_sym)
    end
  end

  # Add a validation method which will be inherited by all the instances, and automatically run before any method call
  def initialize(m, params)
    # Rails.logger.debug "Initializing NonCrudEndpoints"
    # Showing the class name of the instance, and also, if there's a class inheriting from this one, the name of the child class
    # Rails.logger.debug "Class: #{self.class.name} - Child Class: #{self.class.superclass.name if self.class.superclass != Object}"
    # Check if self has the m method, if not, raise a NoMethodError
    raise NoMethodError, "The method #{m} does not exist in #{self.class.name}" unless respond_to? m
    # To avoid having conflicting keys from different classes, we will use a two levels object to store the definitions
    # the first level is the class name, and the second level is the method name
    definitions[self.class.name] ||= {}
    definitions[self.class.name][m.to_sym] ||= {}
    @definition = definitions[self.class.name][m.to_sym].with_indifferent_access

    # self.send(m, { explain: true }) rescue []
    validate_request(params)
    @result = send(m, params)
  end

  def validate_request(params)
    # If there is no definition, return
    nil if @definition.blank?

    # Raise a ValidationError if the request does not match the definition of the verbs expected in the @definition hash
    # raise EndpointValidationError, "The verb \"#{params[:request_verb].presence || "No Verb Provided"}\" is not present in #{@definition.keys.join(", ")}." if @definition.keys.exclude? params[:request_verb]
    # Assuming @definition follows the openapi schema, we can check the request body and query parameters are correct
  end

  # The OpenAPI description of an action, called in the class body (`self.desc ...`): public, as
  # it always was (a `private` above a `def self.` never applied to it).
  def self.desc(endpoint, key, definition)
    definitions[endpoint] ||= {}
    definitions[endpoint][key] = definition
  end

  private

  def get_type(type)
    case type
    when String
      :string
    when Integer
      :integer
    when Float
      :number
    when TrueClass, FalseClass
      :boolean
    when Array
      :array
    when Hash
      :object
    else
      :undefined
    end
  end
end
