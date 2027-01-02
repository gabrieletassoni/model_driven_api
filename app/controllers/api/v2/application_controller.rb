class Api::V2::ApplicationController < ActionController::API
  TRUE_SETTING = %w[true 1 yes on].freeze

  # Whether the security.authorize_custom_actions setting is on (MDA-059; default off).
  def self.authorize_custom_actions?
    TRUE_SETTING.include?(Settings.ns(:security).authorize_custom_actions.to_s.strip.downcase)
  end

  # Detect Locale from Accept-Language headers
  include HttpAcceptLanguage::AutoLocale
  # Actions will be authorized directly in the action
  include CanCan::ControllerAdditions
  include ::ApiExceptionManagement
  # Subject sessions (Api::SubjectSession, model_driven_api#11): its before_actions run before
  # authenticate_request, so they must stay above it.
  include ::ApiSubjectSessionRequests

  attr_accessor :current_user

  before_action :authenticate_request
  before_action :extract_model
  # Before anything is saved: create, update and custom actions read json_attrs only after
  # their side effects.
  before_action :reject_non_hash_json_attrs, if: :reads_json_attrs?
  before_action :find_record, only: [:show, :destroy, :update, :patch]
  # After find_record: it compares the loaded record.
  include ::ApiUserSelfGuard

  # GET :controller/
  def index
    authorize! :index, @model unless custom_action?

    # Custom Action
    status, result, status_number = check_for_custom_action
    return render json: result, status: status_number.presence || 200 if status == true

    # Normal Index Action with Ransack querying
    query = @query.presence || params[:q]
    log_ignored_ransack_conditions(query)
    @q = authorized_scope(:index).ransack(query)
    page = @page.presence || params[:page]
    per = @per.presence || params[:per]
    count = @count.presence || params[:count]
    # One SQL COUNT (MDA-031): ORDER BY is irrelevant to it and would break a DISTINCT subquery.
    @records_count = @q.result.unscope(:order).count(:all)
    # Pagination
    @records = @q.result.page(page).per(per) # (distinct: true) Removing, but I'm not sure, with it I cannot sort in postgres for associated records (throws an exception on misuse of sort with distinct)
    # Content-Range: posts 0-4/27
    range_start = [(page.to_i - 1) * per.to_i, 0].max
    range_end = [0, page.to_i * per.to_i - 1].max
    response.set_header("Content-Range", "#{@model.table_name} #{range_start}-#{range_end}/#{@records_count}")

    status = (@records_count.zero? && params[:always_ok].blank?) ? 404 : 200
    return render json: @records.as_json(json_attrs), status: status if !page.blank?
    return render json: {count: @records_count} if !count.blank?

    render json: @q.result.as_json(json_attrs), status: status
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
    authorize! :create, @model unless custom_action?
    # Custom Action
    status, result, status_number = check_for_custom_action
    return render json: result, status: status_number.presence || 200 if status == true

    # The attributes under the model key, singular or plural; with neither, nothing to create (MDA-034).
    unless @body.is_a?(Hash)
      return api_error(status: 400, errors: "The body must carry the attributes under #{@model.model_name.singular} or #{@model.model_name.route_key}")
    end

    @record = @model.new(writable_attributes(@body))
    # The built record, so the ability's conditions apply to what is being created (MDA-036).
    authorize! :create, @record
    create_once(@record) { render json: @record.to_json(json_attrs), status: 201 }
  end

  def update
    authorize! :update, @record.presence || @model unless custom_action?

    # Custom Action
    status, result, status_number = check_for_custom_action
    return render json: result, status: status_number.presence || 200 if status == true

    # Normal Update Action: authorized as loaded (above) and again as changed (MDA-040), then saved
    # with save! so that validations and callbacks run.
    assign_authorized!(@record, writable_attributes(@body))
    @record.save!

    render json: @record.to_json(json_attrs), status: 200
  end

  # Define the path method as an alias to the update one, they are basically the same method
  alias_method :patch, :update

  def update_multi
    authorize! :update, @model
    ids = multi_ids or return
    authorize_each!(:update, ids)
    attributes = writable_attributes(@body)
    # One transaction: a record refused or invalid after others were assigned rolls them all back.
    @model.transaction do
      @model.where(id: ids).find_each do |record|
        assign_authorized!(record, attributes)
        record.save!
      end
    end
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

  # Every authorized record in one transaction: a blocked destroy rolls them all back (MDA-043).
  def destroy_multi
    authorize! :destroy, @model
    ids = multi_ids or return
    authorize_each!(:destroy, ids)
    @model.transaction { @model.where(id: ids).find_each(&:destroy!) }
    render json: ids.to_json, status: 200
  end

  private

  # Columns a client never writes (MDA-035): the id and the update time. created_at stays writable,
  # MyShop FE writes it to postpone a project row.
  IGNORED_BODY_COLUMNS = %w[id updated_at].freeze

  # Most ids a multi action takes (MDA-043).
  MAX_MULTI_IDS = 200

  def writable_attributes(body)
    return body unless body.is_a?(Hash)

    ignored = body.keys & IGNORED_BODY_COLUMNS
    Rails.logger.info("[model_driven_api] #{@model} body: #{ignored.join(', ')} ignored") if ignored.any?
    body.except(*IGNORED_BODY_COLUMNS)
  end

  # The ids of a multi action (`ids=1,2` or `ids[]=1`), or nil after answering 400.
  def multi_ids
    ids = Array(params[:ids]).flat_map { |value| value.to_s.split(",") }.map(&:strip).reject(&:empty?)
    return api_error(status: 400, errors: "ids is required") && nil if ids.empty?
    return api_error(status: 400, errors: "At most #{MAX_MULTI_IDS} ids") && nil if ids.size > MAX_MULTI_IDS

    ids
  end

  # Ransack drops a condition on an attribute that is not ransackable: the list stays unfiltered, so
  # each dropped key is logged once per request (MDA-032).
  def log_ignored_ransack_conditions(query)
    return unless query.is_a?(Hash)

    ignored = query.except("s", "sorts", "g", "m", "c").keys.reject do |key|
      @model.ransack({key => "x"}, ignore_unknown_conditions: false)
      true
    rescue ArgumentError, Ransack::InvalidSearchError
      false
    end
    Rails.logger.warn("[model_driven_api] #{@model} q: #{ignored.join(', ')} ignored (not searchable)") if ignored.any?
  end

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

  # Assigns the body to the record, authorizing it as changed and each attribute it changes (MDA-040,
  # MDA-141): an attribute-level rule (`can :update, User, [:plant_id], id: user.id`) allows those
  # attributes only, while a rule without attributes allows them all, as CanCanCan reads it. An
  # attribute sent with its current value is no change. A key that is no column (association ids,
  # nested attributes, a virtual writer) is authorized before it is assigned, since an association
  # writer saves at once.
  def assign_authorized!(record, attributes)
    attributes = {} unless attributes.is_a?(Hash)
    (attributes.keys.map(&:to_s) - record.attribute_names).each { |key| authorize! :update, record, key.to_sym }
    record.assign_attributes(attributes)
    guard_own_privileges!(record)
    authorize! :update, record
    record.changed.each { |attribute| authorize! :update, record, attribute.to_sym }
  end

  # Returns true for any custom action request (public or authenticated).
  # Custom actions are self-contained and handle their own authorization logic;
  # the generic CanCan model-level check is not applicable to them.
  def custom_action?
    Api::CustomActionDispatcher.routed_name(request).present?
  end

  # Returns true only for custom actions declared as public (no JWT required).
  # Only by its route: the same action asked with ?do= is a CRUD path's, which needs the JWT.
  # Forces autoloading of the Endpoints::<Model> class so the public_action_registry
  # is populated before authenticate_request checks it.
  def public_custom_action?
    custom_action? && NonCrudEndpoints.public_action?(endpoint_model_name, params[:action_name].to_s)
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
    authorize_custom_action!
    dispatched, body, status = Api::CustomActionDispatcher.call(@model, params, request)
    return false unless dispatched
    @custom_action_dispatched = true
    apply_endpoint_response_headers
    [true, body.to_json(json_attrs), status]
  end

  # With the setting security.authorize_custom_actions on (default off, MDA-059), a custom action
  # needs `can :<action>` on the loaded record, else on the model; public and subject actions are
  # exempt (they have no User). A host turns it on once its abilities cover every action its
  # frontends call.
  def authorize_custom_action!
    return unless self.class.authorize_custom_actions?

    action = Api::CustomActionDispatcher.name(params, request)
    return if action.blank? || public_custom_action? || subject_custom_action?

    authorize! action.to_sym, @record || @model
  end

  # The model name of the custom action's endpoint (Endpoints::<name>), once per request: the resolved
  # model's, the one the dispatcher runs, so the registries are never asked about another endpoint.
  # Loads the endpoint class first, so its public/subject action declarations are registered before
  # the before_action chain checks them, even on the first request. safe_constantize answers nil only
  # when Endpoints::<name> does not exist; an error inside the endpoint file still raises. It never
  # falls back to a top-level constant (Endpoints::String is nil), so only an existing Endpoints::*
  # class can be loaded from the path segment.
  def endpoint_model_name
    @endpoint_model_name ||= requested_model.to_s.tap { |name| "Endpoints::#{name}".safe_constantize }
  end

  # The model the path names, nil when it names none.
  def requested_model
    Api::ModelResolver.for_request(request, controller_path, controller_name)
  rescue Api::ModelResolver::NotFound
    nil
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
    authorization_commands.each do |command|
      check_authorization(command.call(request)) unless @current_user
    end

    jwt = AuthorizeApiRequest.call(request) unless @current_user
    check_authorization(jwt) if jwt
    unless @current_user
      return if refused_subject_session?
      return unauthenticated!(OpenStruct.new({message: @auth_errors}))
    end

    return if refused_forged_request?(jwt)

    params[:current_user_id] = @current_user.id
    renew_session(jwt)
  end

  # Sliding renewal (MDA-007): every authenticated answer carries a new token and the clock resets. In
  # cookie mode (MDA-157, MDA-158) a session held in the cookie is renewed there, and a browser that
  # authenticated another way gets nothing: no new token is issued either, since in single session it
  # would retire the one the client still holds.
  def renew_session(jwt)
    @session_in_cookie = jwt&.from_cookie?
    if @session_in_cookie
      Api::BrowserSession.store(response, JsonWebToken.renew(@current_user.id, jwt.token))
    elsif !token_withheld?
      response.set_header("Token", JsonWebToken.renew(@current_user.id, jwt&.token))
    end
  end

  # Whether the answer to this User must not carry a token: cookie mode, and the client is a browser.
  def token_withheld?
    @current_user.present? && (@session_in_cookie || Api::BrowserSession.browser?(request))
  end

  # Cookie mode's CSRF check (MDA-159, MDA-160): 403 before anything runs, the session not renewed.
  # Returns true when it answered.
  def refused_forged_request?(jwt)
    return false unless jwt&.from_cookie?

    custom_action = !Api::CustomActionDispatcher.name(params, request).nil?
    reason = Api::BrowserSession.forgery(request, custom_action: custom_action)
    return false unless reason

    @current_user = nil
    api_error(status: 403, errors: reason)
    true
  end

  # The Authorize<Header> commands named in security.allowed_authorization_headers (MDA-019): each
  # name stripped, blanks skipped, a name without a command logged and skipped (never a 500).
  def authorization_commands
    Settings.ns(:security).allowed_authorization_headers.to_s.split(",").filter_map do |name|
      name = name.strip
      next if name.empty?

      "Authorize#{name}".safe_constantize.tap do |command|
        unless command
          Rails.logger.warn("[model_driven_api] allowed_authorization_headers: no Authorize#{name} command, skipped")
        end
      end
    end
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
    return @json_attrs if @json_attrs.present?

    model_json_attrs
  end

  # The model's json_attrs, its hidden secrets added to except for the CRUD answers (MDA-116; a custom
  # action's body is its own, and Hash#as_json would drop keys named like a column); one that raises
  # is logged and serializes every column (MDA-120).
  def model_json_attrs
    attrs = @model.json_attrs.presence || {}
    return attrs if @custom_action_dispatched

    secrets = Api::HiddenSecrets.for(@model).map(&:to_sym)
    secrets.empty? ? attrs : ModelDrivenApi.smart_merge(attrs, {except: secrets})
  rescue => e
    Rails.logger.warn("[model_driven_api] #{@model}.json_attrs failed (#{e.class}: #{e.message}): serializing with {}")
    {}
  end

  def extract_model
    @model = Api::ModelResolver.for_request(request, controller_path, controller_name)
    # A catchall or custom-action path that names no class: nothing can serve it (the CRUD and
    # the dispatcher need a class). Info endpoints resolve no model on purpose and carry neither param.
    return not_found! if @model.nil? && request.path_parameters.values_at(:path, :ctrl).any?(&:present?)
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

  # What ApiUserSelfGuard checks: the attributes this version writes.
  def self_update_attributes
    @body
  end

  # Nullifying strong params for API
  def params
    request.parameters
  end
end
