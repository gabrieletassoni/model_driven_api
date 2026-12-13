module ApiExceptionManagement
    extend ActiveSupport::Concern
    
    included do
        # Every environment but development (MDA-126, #25): tests see production's answers, development
        # keeps Rails' error page.
        if respond_to?(:rescue_from) && !Rails.env.development?
            # ORDER MATTERS: Rails tries rescue_from handlers from the LAST declared to the
            # first, so the StandardError catch-all must be declared FIRST. Declared last (as it
            # was until 3.11.0) it shadowed every specific handler below: in production every
            # AccessDenied (wrong login credentials), RecordNotFound, RecordInvalid, CanCan
            # denial... answered 500. Covered by test/lib/concerns/api_exception_management_test.rb.
            rescue_from StandardError, with: :fivehundred!
            rescue_from CanCan::AccessDenied, with: :unauthorized!
            rescue_from AuthenticateUser::AccessDenied, with: :unauthenticated!
            rescue_from ActionController::RoutingError, with: :not_found!
            rescue_from ActiveModel::ForbiddenAttributesError, with: :fivehundred!
            rescue_from ActiveRecord::RecordInvalid, with: :invalid!
            # A destroy blocked by dependent: :restrict_with_error or a before_destroy guard
            # (e.g. Task's time_tables-present guard, docs/adr/0010, host repo) raises this via
            # #destroy! — reuse invalid! since both exceptions expose the same .record interface.
            rescue_from ActiveRecord::RecordNotDestroyed, with: :invalid!
            rescue_from ActiveRecord::RecordNotFound, with: :not_found!
            # Not invalid!: RecordNotUnique carries no .record, so invalid! itself raised and
            # every unique-index violation answered 500.
            rescue_from ActiveRecord::RecordNotUnique, with: :not_unique!
            # A destroy (or update) stopped by a foreign key: the client's problem, not a crash (MDA-127).
            rescue_from ActiveRecord::InvalidForeignKey, with: :still_referenced!
            # Rescue Stale Object in Optimistick locking with stale!
            rescue_from ActiveRecord::StaleObjectError, with: :stale!
            rescue_from EndpointValidationError, with: :endpoint_invalid!
            # A body Rails can't parse (malformed JSON, a duplicate key under json 3) is the client's
            # mistake: 400, never the catch-all 500 (MDA-138).
            rescue_from ActionDispatch::Http::Parameters::ParseError, with: :unparsable_body!
        end

        def unparsable_body! exception = ActionDispatch::Http::Parameters::ParseError.new
            Rails.logger.info("Unparsable request body: #{exception.message}")
            return api_error status: 400, errors: "The request body is not valid JSON"
        end

        # api_error takes keywords only, so it can't be a rescue_from handler itself.
        def endpoint_invalid! exception = EndpointValidationError.new
            return api_error status: 501, errors: exception.message
        end

        def stale! exception = StandardError.new
            return api_error status: 409, errors: exception.message
        end
        
        def unauthenticated! exception = AuthenticateUser::AccessDenied.new
            response.headers['WWW-Authenticate'] = "Token realm=Application"
            return api_error status: 401, errors: exception.message
        end
        
        def unauthorized! exception = CanCan::AccessDenied.new
            return api_error status: 403, errors: exception.message
        end
        
        # A bare StandardError (no message of its own) is a plain "Not found" (MDA-026, MDA-127).
        def not_found! exception = StandardError.new
            message = exception.message
            message = "Not found" if message.blank? || message == exception.class.name
            return api_error status: 404, errors: message
        end
        
        def invalid! exception = StandardError.new
            return api_error status: 422, errors: exception.record.errors 
        end
        
        # The database message names tables, columns and index definitions: log it, don't
        # send it back.
        def not_unique! exception = ActiveRecord::RecordNotUnique.new
            Rails.logger.warn("RecordNotUnique: #{exception.message}")
            return api_error status: 422, errors: "A record with the same unique values already exists"
        end

        # The database message names tables and constraints: log it, don't send it back (MDA-127).
        def still_referenced! exception = ActiveRecord::InvalidForeignKey.new
            Rails.logger.warn("InvalidForeignKey: #{exception.message}")
            return api_error status: 422, errors: "The record is still referenced"
        end

        # The exception's message can name tables, constraints, SQL and code: it is only logged, with
        # the request id the client gets back to quote it (MDA-128, #25).
        def fivehundred! exception = StandardError.new
            request_id = respond_to?(:request) ? request&.request_id : nil
            Rails.logger.error("[model_driven_api] 500 request_id=#{request_id} " \
                               "#{exception.class}: #{exception.message}")
            render json: {error: "Internal server error", request_id: request_id}, status: :internal_server_error
        end
        
        def api_error(status: 501, errors: [])
            # puts errors.full_messages if !Rails.env.production? && errors.respond_to?(:full_messages)
            if errors.blank?
              head status
              return
            end
            
            # For retrocompatibility, I try to send back only strings, as errors
            errors_response = if errors.respond_to?(:full_messages) 
                # Validation Errors
                errors.full_messages.join(", ")
            elsif errors.respond_to?(:error)
                # Generic uncatched error
                errors.error
            elsif errors.respond_to?(:exception)
                # Generic uncatchd error, if the :error property does not exist, exception will
                errors.exception
            elsif errors.is_a? Array
                # An array of values, I like to have them merged
                errors.join(", ")
            else
                # Uncatched Error, comething I don't know, I must return the errors as it is
                errors
            end
            render json: {error: errors_response}, status: status
        end
    end
end