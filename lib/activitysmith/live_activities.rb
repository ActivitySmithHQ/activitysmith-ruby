# frozen_string_literal: true

module ActivitySmith
  class LiveActivities
    TYPE_SEGMENTED_PROGRESS = "segmented_progress"
    TYPE_PROGRESS = "progress"
    TYPE_METRICS = "metrics"
    TYPE_STATS = "stats"
    TYPE_ALERT = "alert"
    TYPE_TIMER = "timer"
    TYPE_VALUE = "value"

    class << self
      def content_state(title:, type: nil, subtitle: nil, message: nil, icon: nil, badge: nil, color: nil, duration_seconds: nil, counts_down: nil, **fields)
        {
          title: title,
          type: type,
          subtitle: subtitle,
          message: message,
          icon: icon,
          badge: badge,
          color: color,
          duration_seconds: duration_seconds,
          counts_down: counts_down
        }.merge(fields).compact
      end

      def alert_icon(symbol, color: nil)
        { symbol: symbol, color: color }.compact
      end

      def alert_badge(title, color: nil)
        { title: title, color: color }.compact
      end

    end

    def initialize(api)
      @api = api
    end

    def start(request = nil, opts = {}, tags: nil, **request_fields)
      @api.start_live_activity(
        normalize_live_activity_request(
          normalize_channels_target(with_tags(combine_request(request, request_fields), tags))
        ),
        opts
      )
    end

    def update(request = nil, opts = {}, tags: nil, **request_fields)
      @api.update_live_activity(normalize_live_activity_request(with_tags(combine_request(request, request_fields), tags)), opts)
    end

    def end(request = nil, opts = {}, tags: nil, **request_fields)
      @api.end_live_activity(normalize_live_activity_request(with_tags(combine_request(request, request_fields), tags)), opts)
    end

    # Starts or updates the Live Activity for this stream. With send_at (a String or a Time) or
    # send_in_seconds the update is scheduled instead: the result is the scheduled send with its schedule_id.
    def stream(stream_key, request = nil, opts = {}, tags: nil, **request_fields)
      put_stream(
        stream_key,
        normalize_live_activity_request(
          normalize_channels_target(with_tags(combine_request(request, request_fields), tags))
        ),
        opts
      )
    end

    # Ends the Live Activity for this stream. With send_at (a String or a Time) or send_in_seconds
    # the end is scheduled instead: the result is the scheduled send with its schedule_id.
    def end_stream(stream_key, request = nil, opts = {}, tags: nil, **request_fields)
      delete_stream(
        stream_key,
        normalize_live_activity_request(with_tags(combine_request(request, request_fields), tags)),
        opts
      )
    end

    # Backward-compatible aliases.
    def start_live_activity(live_activity_start_request, opts = {}, tags: nil)
      @api.start_live_activity(
        normalize_live_activity_request(normalize_channels_target(with_tags(live_activity_start_request, tags))),
        opts
      )
    end

    def update_live_activity(live_activity_update_request, opts = {})
      @api.update_live_activity(normalize_live_activity_request(live_activity_update_request), opts)
    end

    def end_live_activity(live_activity_end_request, opts = {})
      @api.end_live_activity(normalize_live_activity_request(live_activity_end_request), opts)
    end

    def reconcile_live_activity_stream(stream_key, live_activity_stream_request, opts = {}, tags: nil)
      put_stream(
        stream_key,
        normalize_live_activity_request(normalize_channels_target(with_tags(live_activity_stream_request, tags))),
        opts
      )
    end

    def end_live_activity_stream(stream_key, live_activity_stream_delete_request = nil, opts = {})
      delete_stream(stream_key, normalize_live_activity_request(live_activity_stream_delete_request), opts)
    end

    def method_missing(name, *args, &block)
      return @api.public_send(name, *args, &block) if @api.respond_to?(name)

      super
    end

    def respond_to_missing?(name, include_private = false)
      @api.respond_to?(name, include_private) || super
    end

    private

    def put_stream(stream_key, request, opts)
      request = ScheduleTiming.normalize(request)
      return @api.reconcile_live_activity_stream(stream_key, request, opts) unless ScheduleTiming.scheduled?(request)

      ScheduleTiming.call("LiveActivityStreamPutResponse", opts) do |call_opts|
        @api.reconcile_live_activity_stream_with_http_info(stream_key, request, call_opts)
      end
    end

    def delete_stream(stream_key, request, opts)
      request = ScheduleTiming.normalize(request)
      stream_opts = { live_activity_stream_delete_request: request }.merge(opts)
      return @api.end_live_activity_stream(stream_key, stream_opts) unless ScheduleTiming.scheduled?(request)

      ScheduleTiming.call("LiveActivityStreamDeleteResponse", stream_opts) do |call_opts|
        @api.end_live_activity_stream_with_http_info(stream_key, call_opts)
      end
    end

    def combine_request(request, request_fields)
      return request if request_fields.empty?
      return request_fields if request.nil?
      raise ArgumentError, "ActivitySmith: keyword request fields can only be combined with a Hash request" unless request.is_a?(Hash)

      request.merge(request_fields)
    end

    def with_tags(request, tags)
      return request if tags.nil?
      raise ArgumentError, "ActivitySmith: tags can only be combined with a Hash request" unless request.is_a?(Hash)

      request.merge(tags: tags)
    end

    def normalize_live_activity_request(request)
      return request unless request.is_a?(Hash)

      hash = request.dup
      hash
    end

    def normalize_channels_target(request)
      return request unless request.is_a?(Hash)

      hash = request.dup
      return hash if hash.key?(:target) || hash.key?("target")

      channels = hash.key?(:channels) ? hash.delete(:channels) : hash.delete("channels")
      normalized_channels = normalize_channels(channels)
      hash[:target] = { channels: normalized_channels } unless normalized_channels.empty?
      hash
    end

    def normalize_channels(channels)
      case channels
      when String
        channels.split(",").map(&:strip).reject(&:empty?)
      when Array
        channels.map { |channel| channel.is_a?(String) ? channel.strip : nil }.compact.reject(&:empty?)
      else
        []
      end
    end
  end
end
