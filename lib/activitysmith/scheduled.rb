# frozen_string_literal: true

module ActivitySmith
  class Scheduled
    def initialize(api)
      @api = api
    end

    # Lists the Push Notifications and Live Activity updates you scheduled with send_at or send_in_seconds.
    # Filter by status "scheduled" to see what is still waiting.
    def list(status: nil, kind: nil, stream_key: nil, limit: nil, offset: nil, **opts)
      query = {
        status: status&.to_s,
        kind: kind&.to_s,
        stream_key: stream_key,
        limit: limit,
        offset: offset
      }.compact
      @api.list_scheduled_sends(opts.merge(query))
    end

    # Returns one scheduled send with its status and, after it goes out, its result.
    def get(schedule_id, opts = {})
      @api.get_scheduled_send(schedule_id, opts)
    end

    # Cancels a scheduled send before it goes out.
    def cancel(schedule_id, opts = {})
      @api.cancel_scheduled_send(schedule_id, opts)
    end

    # Generated-style aliases.
    def list_scheduled_sends(opts = {})
      @api.list_scheduled_sends(opts)
    end

    def get_scheduled_send(schedule_id, opts = {})
      @api.get_scheduled_send(schedule_id, opts)
    end

    def cancel_scheduled_send(schedule_id, opts = {})
      @api.cancel_scheduled_send(schedule_id, opts)
    end

    def method_missing(name, *args, &block)
      return @api.public_send(name, *args, &block) if @api.respond_to?(name)

      super
    end

    def respond_to_missing?(name, include_private = false)
      @api.respond_to?(name, include_private) || super
    end
  end
end
