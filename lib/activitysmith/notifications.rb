# frozen_string_literal: true

module ActivitySmith
  class Notifications
    def initialize(api)
      @api = api
    end

    # Sends a Push Notification. With send_at (a String or a Time) or send_in_seconds it is scheduled
    # instead: nothing is sent yet, and the result is the scheduled send with its schedule_id.
    # Pass channels (channel slugs) or users (team member emails) to limit who gets it, not both.
    def send(request = nil, opts = {}, tags: nil, **request_fields)
      combined = with_tags(combine_request(request, request_fields), tags)
      assert_single_audience!(combined)
      normalized = ScheduleTiming.normalize(normalize_users_target(normalize_channels_target(combined)))
      assert_valid_media_actions!(normalized)
      assert_valid_interruption_level!(normalized)
      return @api.send_push_notification(normalized, opts) unless ScheduleTiming.scheduled?(normalized)

      ScheduleTiming.call("PushNotificationResponse", opts) do |call_opts|
        @api.send_push_notification_with_http_info(normalized, call_opts)
      end
    end

    # Backward-compatible alias.
    def send_push_notification(push_notification_request = nil, opts = {}, tags: nil, **request_fields)
      send(push_notification_request, opts, tags: tags, **request_fields)
    end

    # Silently replaces a sent Push Notification, using the notification_id returned by send.
    def replace(notification_id, request = nil, opts = {}, tags: nil, **request_fields)
      normalized = with_tags(combine_request(request, request_fields), tags)
      assert_valid_media_actions!(normalized)
      @api.replace_push_notification(notification_id, normalized, opts)
    end

    # Generated-style alias.
    def replace_push_notification(notification_id, push_notification_replace_request = nil, opts = {}, tags: nil, **request_fields)
      replace(notification_id, push_notification_replace_request, opts, tags: tags, **request_fields)
    end

    # Clears a sent Push Notification from the Lock Screen and Notification Center,
    # using the notification_id returned by send. History keeps it.
    def dismiss(notification_id, opts = {})
      @api.dismiss_push_notification(notification_id, opts)
    end

    # Generated-style alias.
    def dismiss_push_notification(notification_id, opts = {})
      dismiss(notification_id, opts)
    end

    def method_missing(name, *args, &block)
      return @api.public_send(name, *args, &block) if @api.respond_to?(name)

      super
    end

    def respond_to_missing?(name, include_private = false)
      @api.respond_to?(name, include_private) || super
    end

    private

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
      normalize_list(channels)
    end

    # Turns a top-level users list (team member emails) into target.users.
    # An explicit target wins. assert_single_audience! has already refused an empty list.
    def normalize_users_target(request)
      return request unless request.is_a?(Hash)
      return request unless request.key?(:users) || request.key?("users")

      hash = request.dup
      users = hash.key?(:users) ? hash.delete(:users) : hash.delete("users")
      return hash if hash.key?(:target) || hash.key?("target")

      normalized_users = normalize_list(users)
      hash[:target] = { users: normalized_users } unless normalized_users.empty?
      hash
    end

    def normalize_list(values)
      case values
      when String
        values.split(",").map(&:strip).reject(&:empty?)
      when Array
        values.map { |value| value.is_a?(String) ? value.strip : nil }.compact.reject(&:empty?)
      else
        []
      end
    end

    def assert_single_audience!(request)
      target = request_value(request, :target)
      # An empty users list would otherwise reach the whole account, so it is never dropped.
      [request_value(request, :users), request_value(target, :users)].each do |users|
        next if users.nil? || !normalize_list(users).empty?

        raise ArgumentError, "ActivitySmith: users must contain at least one email"
      end
      has_channels = !normalize_list(request_value(request, :channels)).empty? ||
                     !normalize_list(request_value(target, :channels)).empty?
      has_users = !normalize_list(request_value(request, :users)).empty? ||
                  !normalize_list(request_value(target, :users)).empty?
      return unless has_channels && has_users

      raise ArgumentError, "ActivitySmith: send either channels or users, not both"
    end

    def assert_valid_media_actions!(request)
      media = request_value(request, :media)
      actions = request_value(request, :actions)
      has_media = media.is_a?(String) ? !media.strip.empty? : !media.nil?
      has_actions = actions.respond_to?(:empty?) ? !actions.empty? : !actions.nil?

      return unless has_media && has_actions

      raise ArgumentError, "ActivitySmith: media cannot be combined with actions"
    end

    def assert_valid_interruption_level!(request)
      level = request_value(request, :interruption_level)
      return if level.nil? || PushInterruptionLevel::VALUES.include?(level.to_s)

      raise ArgumentError, "ActivitySmith: interruption_level must be passive, active, or time-sensitive"
    end

    def request_value(request, key)
      if request.is_a?(Hash)
        return request[key] if request.key?(key)
        return request[key.to_s] if request.key?(key.to_s)

        return nil
      end

      return request.public_send(key) if request.respond_to?(key)

      nil
    end
  end
end
