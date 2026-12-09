class Api::V2::ApplicationController < ActionController::API
  # Detect Locale from Accept-Language headers
  include HttpAcceptLanguage::AutoLocale
  # Actions will be authorized directly in the action
  include CanCan::ControllerAdditions
  include ::ApiExceptionManagement

  attr_accessor :current_user

  # Subject sessions (Api::SubjectSession, model_driven_api#11): what a client sends as the
  # subject id or as response headers is dropped first; the CORS header goes on before anything
  # can refuse the request, so refusals carry it too.
  before_action :drop_client_supplied_session_params, if: :custom_action?
  before_action :set_subject_cors_headers, if: :subject_facing_action?
  before_action :authenticate_request
  before_action :extract_model
  # Before anything is saved: create, update and custom actions read json_attrs only after
  # their side effects.
  before_action :reject_non_hash_json_attrs, if: :reads_json_attrs?
  before_action :find_record, only: [:show, :destroy, :update, :patch]

  # GET :controller/
  def index
    authorize! :index, @model unless custom_action?

    # Custom Action
    status, result, status_number = check_for_custom_action
    return render json: result, status: status_number.presence || 200 if status == true

    # Normal Index Action with Ransack querying
    # Keeping this automation can be too dangerous and lead to unpredicted results
    # TODO: Remove it
    # @q = (@model.column_names.include?("user_id") ? @model.where(user_id: current_user.id) : @model).ransack(@query.presence|| params[:q])
    Rails.logger.debug("Querying for #{@model} with #{@query}: #{@query.presence || params[:q]}")
    @q = authorized_scope(:index).ransack(@query.presence || params[:q])
    page = @page.presence || params[:page]
    per = @per.presence || params[:per]
    # pages_info = (@pages_info.presence || params[:pages_info])
    count = @count.presence || params[:count]
    @records_count = @q.result.length
    Rails.logger.debug("Found #{@records_count.inspect} records")
    @records_all = @q.result
    # Pagination
    @records = @q.result.page(page).per(per) # (distinct: true) Removing, but I'm not sure, with it I cannot sort in postgres for associated records (throws an exception on misuse of sort with distinct)
    # Content-Range: posts 0-4/27
    range_start = [(page.to_i - 1) * per.to_i, 0].max
    range_end = [0, page.to_i * per.to_i - 1].max
    response.set_header("Content-Range", "#{@model.table_name} #{range_start}-#{range_end}/#{@records.total_count}")

    # puts "ALL RECORDS FOUND: #{@records_all.inspect}"
    status = (@records_count.zero? && params[:always_ok].blank?) ? 404 : 200
    # puts "If it's asked for page number, then paginate"
    return render json: @records.as_json(json_attrs), status: status if !page.blank? # (@json_attrs || {})
    # puts "if you ask for count, then return a json object with just the number of objects"
    return render json: {count: @records_count} if !count.blank?
    # puts "Default"
    json_out = @records_all.as_json(json_attrs)
    # puts "JSON ATTRS: #{json_attrs}"
    # puts "JSON OUT: #{json_out}"
    render json: json_out, status: status # (@json_attrs || {})
  end

  def show
    authorize! :show, @record unless custom_action?

    # Custom Show Action
    status, result, status_number = check_for_custom_action
    return render json: result, status: status_number.presence || 200 if status == true

    # Normal Show
    result = @record.to_json(json_attrs)
    render json: result, status: 200
  end

  def create
    # Normal Create Action
    Rails.logger.debug("Creating a new record #{@record}")
    authorize! :create, @record.presence || @model unless custom_action?
    # Custom Action
    status, result, status_number = check_for_custom_action
    return render json: result, status: status_number.presence || 200 if status == true
    # Keeping this automation can be too dangerous and lead to unpredicted results
    # TODO: Remove it
    # @record.user_id = current_user.id if @model.column_names.include? "user_id"
    @record = @model.new(@body)
    create_once(@record) { render json: @record.to_json(json_attrs), status: 201 }
  end

  def update
    authorize! :update, @record.presence || @model unless custom_action?

    # Custom Action
    status, result, status_number = check_for_custom_action
    return render json: result, status: status_number.presence || 200 if status == true

    # Normal Update Action
    # Use save! to be sure to raise an exception if the record is not valid and to trigger all the callbacks for the model during update
    Rails.logger.debug("############################## Updating record #{@record}")
    @record.update!(@body)

    render json: @record.to_json(json_attrs), status: 200
  end

  # Define the path method as an alias to the update one, they are basically the same method
  alias_method :patch, :update

  def update_multi
    authorize! :update, @model
    ids = params[:ids].split(",")
    authorize_each!(:update, ids)
    @model.where(id: ids).update!(@body)
    render json: ids.to_json, status: 200
  end

  def destroy
    authorize! :destroy, @record.presence || @model unless custom_action?

    # Custom Action
    status, result, status_number = check_for_custom_action
    return render json: result, status: status_number.presence || 200 if status == true

    # Normal Destroy Action
    # A validation/before_destroy guard (e.g. dependent: :restrict_with_error) blocking this
    # destroy populates @record.errors — surface it as a 422, not a bodyless 500.
    return api_error(status: 422, errors: @record.errors) unless @record.destroy
    head :ok
  end

  def destroy_multi
    authorize! :destroy, @model

    # Normal Destroy Action
    ids = params[:ids].split(",")
    authorize_each!(:destroy, ids)
    @model.where(id: ids).destroy!(@body)
    render json: ids.to_json, status: 200
  end

  private

  # The records of @model the caller may `action`. CanCanCan ignores a rule's conditions when it
  # authorizes a class (`authorize! :index, @model` passes for `can :read, Thing, user_id: user.id`),
  # so a query that lists records must be scoped by them too. Rules without conditions (the
  # Role/Permission ones, admins' `can :manage, :all`) match every record and leave it unscoped.
  def authorized_scope(action)
    @model.accessible_by(current_ability, action)
  end

  # Checks every record before touching any, so a refused one leaves all of them unchanged.
  def authorize_each!(action, ids)
    @model.where(id: ids).find_each { |record| authorize! action, record }
  end

  # Returns true for any custom action request (public or authenticated).
  # Custom actions are self-contained and handle their own authorization logic;
  # the generic CanCan model-level check is not applicable to them.
  def custom_action?
    params[:action_name].present?
  end

  # Returns true only for custom actions declared as public (no JWT required).
  # Forces autoloading of the Endpoints::<Model> class so the public_action_registry
  # is populated before authenticate_request checks it.
  def public_custom_action?
    return false unless custom_action?
    model_name = params[:ctrl].to_s.classify
    action_name = params[:action_name].to_s
    # Ensure the endpoint class is loaded so its public_action declarations are registered.
    begin
      "Endpoints::#{model_name}".constantize
    rescue
      nil
    end
    NonCrudEndpoints.public_action?(model_name, action_name)
  end

  ## CUSTOM ACTION
  # [GET|PUT|POST|DELETE] :controller?do=:custom_action
  # or
  # [GET|PUT|POST|DELETE] :controller/:id?do=:
  # or
  # [GET|PUT|POST|DELETE] :controller?do=:custom_action-token
  # or
  # [GET|PUT|POST|DELETE] :controller/:id?do=:custom_action-token
  # or
  # [GET|PUT|POST|DELETE] :controller/custom_action/:custom_action
  # or
  # [GET|PUT|POST|DELETE] :controller/custom_action/:custom_action/:id
  def check_for_custom_action
    dispatched, body, status = Api::CustomActionDispatcher.call(@model, params, request)
    return false unless dispatched
    apply_endpoint_response_headers
    [true, body.to_json(json_attrs), status]
  end

  # The response headers an endpoint may set through params[:response_headers] (a subject login
  # action handing out its session token): Token only, anything else is ignored.
  ENDPOINT_RESPONSE_HEADERS = %w[Token].freeze

  def apply_endpoint_response_headers
    headers = params.delete(:response_headers)
    return unless headers.is_a?(Hash)

    headers.slice(*ENDPOINT_RESPONSE_HEADERS).each { |name, value| response.set_header(name, value) }
  end

  def drop_client_supplied_session_params
    params.delete(:response_headers)
    params.delete(Api::SubjectSession.id_param)
  end

  def endpoint_model_name
    model_name = params[:ctrl].to_s.classify
    # Loads the endpoint so its action declarations are registered (see public_custom_action?).
    begin
      "Endpoints::#{model_name}".constantize
    rescue
      nil
    end
    model_name
  end

  def subject_custom_action?
    custom_action? && NonCrudEndpoints.subject_action?(endpoint_model_name, params[:action_name].to_s)
  end

  def subject_facing_action?
    return false unless custom_action?

    model_name = endpoint_model_name
    action = params[:action_name].to_s
    NonCrudEndpoints.subject_action?(model_name, action) || NonCrudEndpoints.subject_login_action?(model_name, action)
  end

  def set_subject_cors_headers
    response.set_header("Access-Control-Allow-Headers", Api::SubjectSession.cors_allow_headers)
  end

  # A subject action runs only with a valid subject session token: 401 otherwise.
  def authenticate_subject
    subject = Api::SubjectSession.subject(bearer_token)
    return unauthenticated!(OpenStruct.new(message: "Invalid or Expired token")) unless subject

    start_subject_request(subject)
  end

  def start_subject_request(subject)
    params[Api::SubjectSession.id_param] = subject.id
    response.set_header("Token", Api::SubjectSession.issue(subject))
  end

  # The info endpoints in Api::SubjectSession.info_actions (info/ntp) also answer a subject
  # session; without a valid subject token they authenticate the User as before.
  def authenticated_subject_on_info_action?
    return false unless controller_name == "info" && Api::SubjectSession.info_actions.include?(action_name)

    subject = Api::SubjectSession.subject(bearer_token)
    return false unless subject

    start_subject_request(subject)
    true
  end

  def bearer_token
    pattern = /^Bearer /
    header = request.headers["Authorization"]
    header.gsub(pattern, "") if header&.match(pattern)
  end

  def class_exists?(class_name)
    klass = Module.const_get(class_name)
    klass.is_a?(Class)
  rescue NameError
    false
  end

  def authenticate_request
    return authenticate_subject if subject_custom_action?
    # Skip auth for public NonCrudEndpoints actions (e.g. vapid_public_key).
    return if public_custom_action?
    return if authenticated_subject_on_info_action?

    @current_user = nil
    Settings.ns(:security).allowed_authorization_headers.split(",").each do |header|
      # puts "Found header #{header}: #{request.headers[header]}"
      check_authorization("Authorize#{header}".constantize.call(request)) unless @current_user
    end

    Rails.logger.debug("Checking for authorization with AuthorizeApiRequest if current_user not already present -> current_user: #{@current_user}")

    check_authorization AuthorizeApiRequest.call(request) unless @current_user
    return unauthenticated!(OpenStruct.new({message: @auth_errors})) unless @current_user

    current_user = @current_user
    params[:current_user_id] = @current_user.id
    # Now every time the user fires off a successful GET request,
    # a new token is generated and passed to them, and the clock resets.
    response.set_header("Token", JsonWebToken.encode(user_id: current_user.id))
  end

  # The actions using @record check it against the caller's abilities (`authorize! action, @record`).
  def find_record
    @record = @model.find(params[:id])
    not_found! if @record.blank?
  end

  # A model may declare `self.creation_key`: the columns identifying a record its client
  # generated. A create whose key matches an existing record is a repeat of a creation that
  # already happened (a client resending after a lost response), so the caller gets that
  # record back instead of a copy.
  def existing_by_creation_key(record)
    return unless @model.respond_to?(:creation_key)

    key = @model.creation_key.index_with { |column| record[column] }
    return if key.values.any?(&:nil?)

    @model.find_by(key)
  end

  # Saves +record+ and yields to render it, unless its creation key matches an existing
  # record, which is rendered instead (render_existing). Shared by v2 and v3, which differ
  # only in how they render.
  def create_once(record)
    existing = existing_by_creation_key(record)
    return render_existing(existing) if existing

    # In its own savepoint, so a unique-index violation leaves any enclosing transaction
    # usable for the lookup that follows it.
    @model.transaction(requires_new: true) { record.save! }
    yield
  rescue ActiveRecord::RecordNotUnique
    # A racing request with the same creation key committed between the lookup and the
    # insert: the unique index stopped this one, so hand back what the other created.
    existing = existing_by_creation_key(record)
    raise unless existing

    render_existing(existing)
  end

  # Only to a caller who could read it anyway (the same check as show): a key is no
  # credential, so guessing someone else's must not hand their record over.
  def render_existing(existing)
    authorize! :show, existing
    render json: existing.to_json(json_attrs), status: 200
  end

  # The request parameters json_attrs reads its options from: `a` is the short alias.
  JSON_ATTRS_PARAMS = %i[a json_attrs].freeze

  # The actions that serialize through json_attrs: every custom action, and the CRUD ones that
  # render the record(s). A new action calling json_attrs belongs here, or a scalar `a` 500s it.
  def reads_json_attrs?
    custom_action? || %w[index show create update patch].include?(action_name)
  end

  # `a` and `json_attrs` carry serialization options as a hash (?a[only][]=id); a scalar or an
  # array answers 400 naming the parameter, in every environment (the ApiExceptionManagement
  # handlers are production-only).
  def reject_non_hash_json_attrs
    name = JSON_ATTRS_PARAMS.find { |key| params[key].present? && !params[key].is_a?(Hash) }
    api_error(status: 400, errors: "The #{name} parameter must be a hash, e.g. #{name}[only][]=id") if name
  end

  def json_attrs
    # In order of importance: if you send the configuration via querystring you are ok
    # has precedence over if you have setup the json_attrs in the model concern
    # (JSON_ATTRS_PARAMS order: json_attrs wins over a; reject_non_hash_json_attrs ran first).
    # Options from the request follow the conventions of Api::V2::RequestJsonAttrs (private ticket 6285).
    from_params = nil
    JSON_ATTRS_PARAMS.each { |key| from_params = params[key].deep_symbolize_keys if params[key].present? }
    return Api::V2::RequestJsonAttrs.from_params(from_params) if from_params.present?
    begin
      @json_attrs.presence || @model.json_attrs.presence || {}
    rescue
      {}
    end
  end

  def extract_model
    @model = Api::ModelResolver.resolve(params, controller_path, controller_name)
    # A catchall or custom-action path that names no class: nothing can serve it (the CRUD and
    # the dispatcher need a class). Info endpoints resolve no model on purpose and carry neither param.
    return not_found! if @model.nil? && (params[:path].present? || params[:ctrl].present?)
    @body = begin
      params[@model.model_name.singular].presence || params[@model.model_name.route_key]
    rescue
      params
    end
  rescue Api::ModelResolver::NotFound
    not_found!
  end

  def check_authorization(cmd)
    Rails.logger.debug("Checking authorization: #{cmd.inspect}")
    if cmd.success?
      @current_user = cmd.result
    else
      @auth_errors = cmd.errors
    end
  end

  # Nullifying strong params for API
  def params
    request.parameters
  end
end
