# The controller side of subject sessions (Api::SubjectSession, model_driven_api#11, ADR 0007),
# included by Api::V2::ApplicationController (and so by v3): what a client sends as the subject id
# or as response headers is dropped first; the CORS header goes on before anything can refuse the
# request, so refusals carry it too; a subject action runs only with a valid subject token, which
# every answer renews in the Token header.
#
# Relies on the including controller's custom_action?, endpoint_model_name and token_withheld?;
# the controller's authenticate_request calls authenticate_subject and authenticated_subject_on_info_action?.
module ApiSubjectSessionRequests
  extend ActiveSupport::Concern

  # The response headers an endpoint may set through params[:response_headers] (a subject login
  # action handing out its session token): Token only, anything else is ignored.
  ENDPOINT_RESPONSE_HEADERS = %w[Token].freeze

  included do
    # Declared on inclusion, so they run before the controller's own authenticate_request.
    before_action :drop_client_supplied_session_params, if: :named_action
    before_action :set_subject_cors_headers, if: :subject_facing_action?
  end

  private

  def apply_endpoint_response_headers
    headers = params.delete(:response_headers)
    # Cookie mode: a User's browser never sees a token, whoever issued it (MDA-160).
    return if token_withheld? || !headers.is_a?(Hash)

    headers.slice(*ENDPOINT_RESPONSE_HEADERS).each { |name, value| response.set_header(name, value) }
  end

  # Also the caller's id: authentication sets it, so a public action never sees a client's (MDA-062).
  def drop_client_supplied_session_params
    params.delete(:response_headers)
    params.delete(Api::SubjectSession.id_param)
    params.delete(:current_user_id)
  end

  # The action this request would run, by route or by ?do= (MDA-167).
  def named_action
    Api::CustomActionDispatcher.name(params, request).presence
  end

  def subject_custom_action?
    named_action.present? && NonCrudEndpoints.subject_action?(endpoint_model_name, named_action.to_s)
  end

  def subject_facing_action?
    custom_action? && NonCrudEndpoints.subject_facing_action?(endpoint_model_name, params[:action_name].to_s)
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

  # A request the User authentication refused may still carry a valid subject session token: the
  # session is fine, the path just isn't open to it (model_driven_api#12). Answering 401 would make
  # its client drop a live session, so it gets 403 where the path serves Users and 404 where it
  # serves nothing. The token is not renewed. Returns true when it answered.
  def refused_subject_session?
    return false unless Api::SubjectSession.subject(bearer_token)

    if subject_refused_path_exists?
      unauthorized!(CanCan::AccessDenied.new("Not available to this session"))
    else
      not_found!(StandardError.new("Not found"))
    end
    true
  end

  # The same rules that would serve the request to a User: a routed info endpoint, a custom action
  # the dispatcher can dispatch, or a concrete model for the CRUD.
  def subject_refused_path_exists?
    return true if controller_name == "info"

    model = begin
      Api::ModelResolver.resolve(params, controller_path, controller_name)
    rescue Api::ModelResolver::NotFound
      nil
    end
    action = Api::CustomActionDispatcher.name(params, request)
    return Api::CustomActionDispatcher.action?(model, action.to_s) if action

    !model.nil?
  end

  def bearer_token
    pattern = /^Bearer /
    header = request.headers["Authorization"]
    header.gsub(pattern, "") if header&.match(pattern)
  end
end
