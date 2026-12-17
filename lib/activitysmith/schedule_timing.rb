# frozen_string_literal: true

require "time"
require "date"

module ActivitySmith
  # Shared handling for send_at and send_in_seconds on send, stream, and end_stream.
  module ScheduleTiming
    BOTH_FIELDS_MESSAGE = "ActivitySmith: send either send_at or send_in_seconds, not both"

    module_function

    # Checks the timing fields and turns a Time or DateTime send_at into an ISO 8601 UTC string.
    def normalize(request)
      send_at = field(request, :send_at)
      send_in_seconds = field(request, :send_in_seconds)
      raise ArgumentError, BOTH_FIELDS_MESSAGE if !send_at.nil? && !send_in_seconds.nil?

      iso = to_iso8601(send_at)
      return request if iso.equal?(send_at)

      if request.is_a?(Hash)
        copy = request.dup
        copy[request.key?(:send_at) ? :send_at : "send_at"] = iso
        return copy
      end

      copy = request.dup
      copy.send_at = iso
      copy
    end

    def scheduled?(request)
      !field(request, :send_at).nil? || !field(request, :send_in_seconds).nil?
    end

    # The generated client decodes every success with the 200 response model, which drops schedule_id
    # from a 202. Ask it for the raw JSON instead and pick the model from the status code.
    def call(default_model, opts)
      data, status_code, _headers = yield(opts.merge(debug_return_type: "Object"))
      model = status_code == 202 ? "ScheduledSendAcceptedResponse" : default_model
      return data unless data.is_a?(Hash)

      OpenapiClient.const_get(model).build_from_hash(data)
    end

    def to_iso8601(value)
      case value
      when nil, String
        value
      when Time
        value.getutc.iso8601(3)
      when DateTime
        value.to_time.getutc.iso8601(3)
      when Date
        raise ArgumentError, "ActivitySmith: send_at needs a time with a time zone, not only a date"
      else
        raise ArgumentError, "ActivitySmith: send_at must be a String or a Time"
      end
    end

    def field(request, key)
      if request.is_a?(Hash)
        return request[key] if request.key?(key)
        return request[key.to_s] if request.key?(key.to_s)

        return nil
      end

      request.respond_to?(key) ? request.public_send(key) : nil
    end
  end
end
