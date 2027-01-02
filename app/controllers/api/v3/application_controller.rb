class Api::V3::ApplicationController < Api::V2::ApplicationController
  include Pagy::Backend

  # The largest page[size] (MDA-048): MODEL_DRIVEN_API_MAX_PAGE_SIZE when a positive integer, else 1000.
  def self.max_page_size
    value = Integer(ENV["MODEL_DRIVEN_API_MAX_PAGE_SIZE"].to_s, exception: false)
    value&.positive? ? value : 1000
  end

  def index
    authorize! :index, @model unless custom_action?

    status, result, status_number = check_for_custom_action
    return render json: result, status: status_number.presence || 200 if status == true

    return if reject_bad_index_params

    records, total = paginate(apply_sorting(apply_filters(authorized_scope(:index))))
    serializer = Api::V3::SerializerFactory.serializer_for(@model)
    render json: serializer.new(records, **serializer_opts).serializable_hash.merge(meta: {total: total}),
      status: :ok
  end

  def show
    authorize! :show, @record unless custom_action?

    status, result, status_number = check_for_custom_action
    return render json: result, status: status_number.presence || 200 if status == true

    return if reject_unknown_include

    serializer = Api::V3::SerializerFactory.serializer_for(@model)
    render json: serializer.new(@record, **serializer_opts).serializable_hash, status: :ok
  end

  def create
    authorize! :create, @model unless custom_action?

    status, result, status_number = check_for_custom_action
    return render json: result, status: status_number.presence || 200 if status == true

    record = @model.new(writable_attributes(jsonapi_attributes))
    # The built record, so the ability's conditions apply to what is being created (MDA-052).
    authorize! :create, record
    create_once(record) do
      serializer = Api::V3::SerializerFactory.serializer_for(@model)
      render json: serializer.new(record, **serializer_opts).serializable_hash, status: :created
    end
  end

  def update
    authorize! :update, @record unless custom_action?

    status, result, status_number = check_for_custom_action
    return render json: result, status: status_number.presence || 200 if status == true

    # Authorized as loaded (above) and again as changed, attribute by attribute (MDA-040, MDA-141).
    assign_authorized!(@record, writable_attributes(jsonapi_attributes))
    @record.save!
    serializer = Api::V3::SerializerFactory.serializer_for(@model)
    render json: serializer.new(@record, **serializer_opts).serializable_hash, status: :ok
  end

  alias_method :patch, :update

  def destroy
    authorize! :destroy, @record unless custom_action?

    status, result, status_number = check_for_custom_action
    return render json: result, status: status_number.presence || 200 if status == true

    @record.destroy!
    head :no_content
  end

  private

  # v3 serializes through SerializerFactory and never reads `a`/`json_attrs`; only its custom
  # actions (plain JSON, via check_for_custom_action) do.
  def reads_json_attrs?
    custom_action?
  end

  def self_update_attributes
    jsonapi_attributes
  end

  # v2's read check, with a JSON:API envelope.
  def render_existing(existing)
    authorize! :show, existing
    serializer = Api::V3::SerializerFactory.serializer_for(@model)
    render json: serializer.new(existing, **serializer_opts).serializable_hash, status: :ok
  end

  # The page's records and the total. A page past the last is empty, not an error (MDA-048), without
  # Pagy's overflow extra, which would change Pagy's default for the whole host.
  def paginate(scope)
    pagy, records = pagy(scope, page: page_number, limit: page_size)
    [records, pagy.count]
  rescue Pagy::OverflowError => e
    [@model.none, e.pagy.count]
  end

  # Client mistakes answer 400 naming the parameter (MDA-047..MDA-049), before any query runs.
  # Returns true when it answered.
  def reject_bad_index_params
    error = filter_error || page_error("number", nil) || page_error("size", self.class.max_page_size)
    return api_error(status: 400, errors: error) || true if error

    reject_unknown_include
  end

  def filter_error
    "The filter parameter must be a hash, e.g. filter[name]=x" if params.key?("filter") && !params["filter"].is_a?(Hash)
  end

  # The error for page[+key+] when it is not a positive integer (at most +max+), else nil.
  def page_error(key, max)
    raw = params.dig("page", key)
    return if raw.nil?

    value = Integer(raw.to_s, exception: false)
    return if value&.positive? && (max.nil? || value <= max)

    "page[#{key}] must be #{max ? "between 1 and #{max}" : 'a positive integer'}"
  end

  def reject_unknown_include
    relationships = Api::V3::SerializerFactory.serializer_for(@model).relationships_to_serialize || {}
    unknown = requested_includes.map { |name| name.to_s.split(".").first } - relationships.keys.map(&:to_s)
    return false if unknown.empty?

    api_error(status: 400, errors: "The include parameter names an unknown relationship: #{unknown.join(', ')}") || true
  end

  def apply_filters(scope)
    filter_params = params[:filter] || {}
    filter_params.each do |field, value|
      next unless @model.ransackable_attributes.include?(field.to_s)
      scope = scope.where(field => value)
    end
    scope
  end

  # Sorts only by fields the model lets Ransack sort by, like `filter`: ordering by a hidden secret
  # would reveal it (private ticket 6313). Other fields are ignored.
  def apply_sorting(scope)
    return scope if params[:sort].blank?
    sortable = @model.ransortable_attributes & @model.column_names # a ransacker is no column to order by
    params[:sort].to_s.split(",").each do |field|
      name, direction = field.start_with?("-") ? [field[1..], :desc] : [field, :asc]
      next unless sortable.include?(name)
      scope = scope.order(name => direction)
    end
    scope
  end

  def page_number
    (params.dig("page", "number") || 1).to_i
  end

  def page_size
    (params.dig("page", "size") || Pagy::DEFAULT[:limit] || 20).to_i
  end

  # An object, as JSON:API has it: anything else (an array of pairs) is no attributes.
  def jsonapi_attributes
    attributes = params.dig("data", "attributes")
    attributes.is_a?(Hash) ? attributes : {}
  end

  # Hybrid sideloading: json_attrs[:include] keys are the default;
  # the client can override with ?include=assoc1,assoc2 (empty string = no sideloads).
  def requested_includes
    return default_includes if params["include"].nil?
    params["include"].to_s.split(",").filter_map { |s| s.strip.to_sym unless s.strip.empty? }
  end

  def default_includes
    jattrs = @model.respond_to?(:json_attrs) ? (@model.json_attrs || {}) : {}
    Array(jattrs[:include]).flat_map do |item|
      case item
      when Hash then item.keys
      when Symbol then [item]
      else []
      end
    end
  end

  # JSON:API sparse fieldsets: ?fields[roles]=name,lock_version
  def sparse_fields
    return {} if params["fields"].blank?
    params["fields"].to_h.transform_keys(&:to_sym).transform_values { |v| v.to_s.split(",").map(&:to_sym) }
  end

  def serializer_opts
    opts = {}
    includes = requested_includes
    opts[:include] = includes if includes.any?
    fields = sparse_fields
    opts[:fields] = fields if fields.any?
    opts
  end
end
