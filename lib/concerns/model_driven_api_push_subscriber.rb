module ModelDrivenApiPushSubscriber
  extend ActiveSupport::Concern

  # The Web Push subscription keys: only the push service needs them, so the API takes them (subscribe)
  # and never answers them (MDA-076, MDA-116; #24). write_only_attributes makes them API-hidden
  # secrets: out of v2 and v3 answers, a[only] and Ransack.
  WRITE_ONLY = %i[p256dh auth].freeze

  included do
    cattr_accessor :json_attrs
    self.json_attrs = ModelDrivenApi.smart_merge((json_attrs || {}), {
      except: WRITE_ONLY,
      include: {
        user: {
          only: %i[id email name surname]
        }
      }
    })

    def self.write_only_attributes
      WRITE_ONLY
    end
  end
end
