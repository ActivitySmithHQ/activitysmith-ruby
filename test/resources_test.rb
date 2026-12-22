# frozen_string_literal: true

require_relative "test_helper"
require "json"
require File.expand_path("../generated/activitysmith_openapi/models/live_activity_action", __dir__)
require File.expand_path("../generated/activitysmith_openapi/models/live_activity_action_type", __dir__)
require File.expand_path("../generated/activitysmith_openapi/models/push_notification_action", __dir__)
require File.expand_path("../generated/activitysmith_openapi/models/push_notification_action_type", __dir__)
require File.expand_path("../generated/activitysmith_openapi/models/push_notification_request", __dir__)

class FakePushApi
  attr_reader :calls

  def initialize
    @calls = []
  end

  def send_push_notification(request, opts = {})
    @calls << [:send_push_notification, request, opts]
    { ok: true }
  end

  def replace_push_notification(notification_id, request, opts = {})
    @calls << [:replace_push_notification, notification_id, request, opts]
    { ok: true }
  end

  def dismiss_push_notification(notification_id, opts = {})
    @calls << [:dismiss_push_notification, notification_id, opts]
    { success: true, notification_id: notification_id }
  end

  def send_push_notification_with_http_info(request, opts = {})
    @calls << [:send_push_notification_with_http_info, request, opts]
    [:ok, 200, {}]
  end
end

class FakeLiveApi
  attr_reader :calls

  def initialize
    @calls = []
  end

  def start_live_activity(request, opts = {})
    @calls << [:start_live_activity, request, opts]
    { activity_id: "act-1" }
  end

  def update_live_activity(request, opts = {})
    @calls << [:update_live_activity, request, opts]
    { ok: true }
  end

  def end_live_activity(request, opts = {})
    @calls << [:end_live_activity, request, opts]
    { ok: true }
  end

  def end_live_activity_with_http_info(request, opts = {})
    @calls << [:end_live_activity_with_http_info, request, opts]
    [:ok, 200, {}]
  end

  def reconcile_live_activity_stream(stream_key, request, opts = {})
    @calls << [:reconcile_live_activity_stream, stream_key, request, opts]
    { success: true, operation: "started", stream_key: stream_key }
  end

  def end_live_activity_stream(stream_key, opts = {})
    @calls << [:end_live_activity_stream, stream_key, opts]
    { success: true, operation: "ended", stream_key: stream_key }
  end
end

class FakeMetricsApi
  attr_reader :calls

  def initialize
    @calls = []
  end

  def update_metric_value(key, request, opts = {})
    @calls << [:update_metric_value, key, request, opts]
    { metric: { key: key } }
  end
end

class FakeDevicesApi
  attr_reader :calls

  def initialize
    @calls = []
  end

  def list_account_devices(opts = {})
    @calls << [:list_account_devices, opts]
    { devices: [] }
  end
end

class ResourcesTest < Minitest::Test
  def test_notifications_dismiss_and_alias
    api = FakePushApi.new
    resource = ActivitySmith::Notifications.new(api)

    assert_equal({ success: true, notification_id: "pn1" }, resource.dismiss("pn1"))
    resource.dismiss_push_notification("pn2")

    assert_equal(
      [
        [:dismiss_push_notification, "pn1", {}],
        [:dismiss_push_notification, "pn2", {}]
      ],
      api.calls
    )
  end

  def test_devices_list_and_alias
    api = FakeDevicesApi.new
    resource = ActivitySmith::Devices.new(api)

    assert_equal({ devices: [] }, resource.list)
    resource.list(include_inactive: true, limit: 10)
    resource.list(include_inactive: false, offset: 0)
    resource.list_account_devices(limit: 5)

    assert_equal(
      [
        [:list_account_devices, {}],
        [:list_account_devices, { limit: 10, include_inactive: true }],
        [:list_account_devices, { offset: 0, include_inactive: false }],
        [:list_account_devices, { limit: 5 }]
      ],
      api.calls
    )
  end

  def test_notifications_short_and_legacy_methods
    api = FakePushApi.new
    resource = ActivitySmith::Notifications.new(api)
    payload = { title: "Build Failed" }

    assert_equal({ ok: true }, resource.send(payload))
    assert_equal({ ok: true }, resource.send_push_notification(payload))

    assert_equal(
      [
        [:send_push_notification, payload, {}],
        [:send_push_notification, payload, {}]
      ],
      api.calls
    )
  end

  def test_notifications_replace_and_alias
    api = FakePushApi.new
    resource = ActivitySmith::Notifications.new(api)

    assert_equal({ ok: true }, resource.replace("pn1", title: "Answered from desk", tags: []))
    assert_equal({ ok: true }, resource.replace_push_notification("pn1", { title: "Again" }))

    assert_equal(
      [
        [:replace_push_notification, "pn1", { title: "Answered from desk", tags: [] }, {}],
        [:replace_push_notification, "pn1", { title: "Again" }, {}]
      ],
      api.calls
    )
  end

  def test_notifications_replace_rejects_media_and_actions
    resource = ActivitySmith::Notifications.new(FakePushApi.new)
    error = assert_raises(ArgumentError) do
      resource.replace(
        "pn1",
        title: "Done",
        media: "https://cdn.activitysmith.com/voice_over.mp3",
        actions: [{ title: "Open", type: "open_url", url: "https://example.com" }]
      )
    end
    assert_equal "ActivitySmith: media cannot be combined with actions", error.message
  end

  def test_notifications_map_channels_to_target
    api = FakePushApi.new
    resource = ActivitySmith::Notifications.new(api)

    resource.send({ title: "Build Failed", channels: %w[devs ops] })
    resource.send_push_notification({ title: "Build Failed", channels: "devs,ops" })

    expected = { title: "Build Failed", target: { channels: %w[devs ops] } }
    assert_equal(
      [
        [:send_push_notification, expected, {}],
        [:send_push_notification, expected, {}]
      ],
      api.calls
    )
  end

  def test_notifications_map_users_to_target
    api = FakePushApi.new
    resource = ActivitySmith::Notifications.new(api)

    resource.send({ title: "Build Failed", users: %w[alex@example.com sam@example.com] })
    resource.send(title: "Build Failed", users: %w[alex@example.com sam@example.com])
    resource.send({ "title" => "Build Failed", "users" => [" alex@example.com ", "sam@example.com"] })
    resource.send_push_notification({ title: "Build Failed", users: "alex@example.com, sam@example.com" })

    target = { users: %w[alex@example.com sam@example.com] }
    assert_equal(
      [
        [:send_push_notification, { title: "Build Failed", target: target }, {}],
        [:send_push_notification, { title: "Build Failed", target: target }, {}],
        [:send_push_notification, { "title" => "Build Failed", target: target }, {}],
        [:send_push_notification, { title: "Build Failed", target: target }, {}]
      ],
      api.calls
    )
  end

  def test_notifications_pass_explicit_target_users_through
    api = FakePushApi.new
    resource = ActivitySmith::Notifications.new(api)

    resource.send({ title: "Build Failed", target: { users: ["alex@example.com"] } })
    resource.send({ "title" => "Build Failed", "target" => { "users" => ["alex@example.com"] } })

    assert_equal(
      [
        [:send_push_notification, { title: "Build Failed", target: { users: ["alex@example.com"] } }, {}],
        [:send_push_notification, { "title" => "Build Failed", "target" => { "users" => ["alex@example.com"] } }, {}]
      ],
      api.calls
    )
  end

  def test_notifications_reject_empty_users
    api = FakePushApi.new
    resource = ActivitySmith::Notifications.new(api)

    [
      -> { resource.send({ title: "Build Failed", users: [] }) },
      -> { resource.send(title: "Build Failed", users: []) },
      -> { resource.send({ "title" => "Build Failed", "users" => [] }) },
      -> { resource.send({ title: "Build Failed", users: " , " }) },
      -> { resource.send({ title: "Build Failed", users: [" "] }) },
      -> { resource.send({ title: "Build Failed", target: { users: [] } }) },
      -> { resource.send({ "title" => "Build Failed", "target" => { "users" => [] } }) },
      -> { resource.send({ title: "Build Failed", users: [], send_in_seconds: 60 }) },
      -> { resource.send_push_notification({ title: "Build Failed", users: [] }) }
    ].each do |call|
      error = assert_raises(ArgumentError, &call)
      assert_equal "ActivitySmith: users must contain at least one email", error.message
    end
    assert_empty api.calls
  end

  def test_notifications_treat_nil_users_as_absent_and_keep_dropping_empty_channels
    api = FakePushApi.new
    resource = ActivitySmith::Notifications.new(api)

    resource.send({ title: "Build Failed", users: nil })
    resource.send({ title: "Build Failed", channels: [] })

    assert_equal([[:send_push_notification, { title: "Build Failed" }, {}]] * 2, api.calls)
  end

  def test_notifications_reject_users_with_channels
    api = FakePushApi.new
    resource = ActivitySmith::Notifications.new(api)

    [
      -> { resource.send({ title: "x", users: ["alex@example.com"], channels: ["ops"] }) },
      -> { resource.send(title: "x", users: "alex@example.com", channels: "ops") },
      -> { resource.send({ "title" => "x", "users" => ["alex@example.com"], "channels" => ["ops"] }) },
      -> { resource.send({ title: "x", target: { users: ["alex@example.com"], channels: ["ops"] } }) },
      -> { resource.send({ "title" => "x", "target" => { "users" => ["alex@example.com"], "channels" => ["ops"] } }) },
      -> { resource.send({ title: "x", users: ["alex@example.com"], target: { channels: ["ops"] } }) },
      -> { resource.send({ title: "x", channels: ["ops"], target: { users: ["alex@example.com"] } }) },
      -> { resource.send_push_notification({ title: "x", users: ["alex@example.com"], channels: ["ops"], send_in_seconds: 60 }) }
    ].each do |call|
      error = assert_raises(ArgumentError, &call)
      assert_equal "ActivitySmith: send either channels or users, not both", error.message
    end
    assert_empty api.calls
  end

  def test_notifications_add_tags
    api = FakePushApi.new
    resource = ActivitySmith::Notifications.new(api)

    resource.send(
      { title: "Build Failed" },
      tags: ["user:382", "environment:production"]
    )
    resource.send_push_notification(
      { title: "Build Failed" },
      tags: ["user:382", "environment:production"]
    )

    expected = {
      title: "Build Failed",
      tags: ["user:382", "environment:production"]
    }
    assert_equal(
      [
        [:send_push_notification, expected, {}],
        [:send_push_notification, expected, {}]
      ],
      api.calls
    )
  end

  def test_notifications_preserve_media_and_redirection
    api = FakePushApi.new
    resource = ActivitySmith::Notifications.new(api)

    payload = {
      title: "Voice Over Generated",
      media: "https://cdn.activitysmith.com/voice_over.mp3",
      redirection: "https://studio.acme.com/voice-overs/482/review"
    }

    resource.send(payload)
    resource.send(
      title: "Run Shortcut",
      redirection: "shortcuts://run-shortcut?name=Jarvis"
    )

    assert_equal(
      [
        [:send_push_notification, payload, {}],
        [
          :send_push_notification,
          {
            title: "Run Shortcut",
            redirection: "shortcuts://run-shortcut?name=Jarvis"
          },
          {}
        ]
      ],
      api.calls
    )
  end

  def test_notifications_reject_media_and_actions
    api = FakePushApi.new
    resource = ActivitySmith::Notifications.new(api)

    error = assert_raises(ArgumentError) do
      resource.send(
        {
          title: "Voice Over Generated",
          media: "https://cdn.activitysmith.com/voice_over.mp3",
          actions: [{ title: "Open", type: "open_url", url: "https://example.com" }]
        }
      )
    end

    assert_equal "ActivitySmith: media cannot be combined with actions", error.message
    assert_empty api.calls
  end

  def test_notifications_preserve_shortcuts_open_url_actions
    api = FakePushApi.new
    resource = ActivitySmith::Notifications.new(api)

    payload = {
      title: "Task finished",
      actions: [
        {
          title: "Run Shortcut",
          type: "open_url",
          url: "shortcuts://run-shortcut?name=Jarvis"
        }
      ]
    }

    resource.send(payload)

    assert_equal(
      [
        [:send_push_notification, payload, {}]
      ],
      api.calls
    )
  end

  def test_generated_push_notification_open_url_allows_shortcuts
    action = OpenapiClient::PushNotificationAction.new(
      title: "Chat",
      type: OpenapiClient::PushNotificationActionType::OPEN_URL,
      url: "shortcuts://run-shortcut?name=JARVIS"
    )

    assert action.valid?
  end

  def test_generated_push_notification_redirection_allows_shortcuts
    request = OpenapiClient::PushNotificationRequest.new(
      title: "Task finished",
      redirection: "shortcuts://run-shortcut?name=Jarvis"
    )

    assert request.valid?
  end

  def test_generated_live_activity_open_url_allows_shortcuts
    action = OpenapiClient::LiveActivityAction.new(
      title: "Chat",
      type: OpenapiClient::LiveActivityActionType::OPEN_URL,
      url: "shortcuts://run-shortcut?name=JARVIS"
    )

    assert action.valid?
  end

  def test_live_activities_short_and_legacy_methods
    api = FakeLiveApi.new
    resource = ActivitySmith::LiveActivities.new(api)

    start_payload = {
      content_state: {
        title: "Deploy",
        number_of_steps: 4,
        current_step: 1,
        type: "segmented_progress"
      }
    }
    update_payload = {
      activity_id: "act-1",
      content_state: { title: "Deploy", current_step: 2 }
    }
    end_payload = {
      activity_id: "act-1",
      content_state: { title: "Deploy", current_step: 4 }
    }

    resource.start(start_payload)
    resource.update(update_payload)
    resource.end(end_payload)
    resource.start_live_activity(start_payload)
    resource.update_live_activity(update_payload)
    resource.end_live_activity(end_payload)

    assert_equal(
      [
        [:start_live_activity, start_payload, {}],
        [:update_live_activity, update_payload, {}],
        [:end_live_activity, end_payload, {}],
        [:start_live_activity, start_payload, {}],
        [:update_live_activity, update_payload, {}],
        [:end_live_activity, end_payload, {}]
      ],
      api.calls
    )
  end

  def test_live_activities_start_maps_channels_to_target
    api = FakeLiveApi.new
    resource = ActivitySmith::LiveActivities.new(api)

    payload = {
      content_state: {
        title: "Deploy",
        number_of_steps: 4,
        current_step: 1,
        type: "segmented_progress"
      },
      channels: %w[devs ops]
    }

    resource.start(payload)
    resource.start_live_activity(payload)

    expected = {
      content_state: {
        title: "Deploy",
        number_of_steps: 4,
        current_step: 1,
        type: "segmented_progress"
      },
      target: { channels: %w[devs ops] }
    }

    assert_equal(
      [
        [:start_live_activity, expected, {}],
        [:start_live_activity, expected, {}]
      ],
      api.calls
    )
  end

  def test_live_activities_add_tags
    api = FakeLiveApi.new
    resource = ActivitySmith::LiveActivities.new(api)
    payload = {
      content_state: {
        title: "Deploy",
        number_of_steps: 4,
        current_step: 1,
        type: "segmented_progress"
      }
    }

    resource.start(payload, tags: ["user:382", "deployment"])
    resource.start_live_activity(payload, tags: ["user:382", "deployment"])
    resource.stream(
      "deploy",
      payload,
      tags: ["user:382", "environment:production"]
    )
    resource.reconcile_live_activity_stream(
      "deploy",
      payload,
      tags: ["user:382", "environment:production"]
    )

    assert_equal(
      [
        [:start_live_activity, payload.merge(tags: ["user:382", "deployment"]), {}],
        [:start_live_activity, payload.merge(tags: ["user:382", "deployment"]), {}],
        [
          :reconcile_live_activity_stream,
          "deploy",
          payload.merge(tags: ["user:382", "environment:production"]),
          {}
        ],
        [
          :reconcile_live_activity_stream,
          "deploy",
          payload.merge(tags: ["user:382", "environment:production"]),
          {}
        ]
      ],
      api.calls
    )
  end

  def test_live_activities_support_progress_payloads
    api = FakeLiveApi.new
    resource = ActivitySmith::LiveActivities.new(api)

    payload = {
      content_state: {
        title: "Render export",
        subtitle: "encoding frames",
        type: "progress",
        percentage: 67,
        color: "purple"
      }
    }

    resource.start(payload)

    assert_equal(
      [
        [:start_live_activity, payload, {}]
      ],
      api.calls
    )
  end

  def test_live_activities_support_timer_payloads
    api = FakeLiveApi.new
    resource = ActivitySmith::LiveActivities.new(api)

    state = ActivitySmith::LiveActivities.content_state(
      title: "Benchmark Run",
      subtitle: "sampling performance",
      type: ActivitySmith::LiveActivities::TYPE_TIMER,
      duration_seconds: 300,
      counts_down: true,
      color: "cyan"
    )

    resource.start(content_state: state)
    resource.update(
      activity_id: "act-1",
      content_state: ActivitySmith::LiveActivities.content_state(
        title: "Benchmark Run",
        type: ActivitySmith::LiveActivities::TYPE_TIMER,
        subtitle: "complete",
        color: "cyan"
      )
    )

    assert_equal(
      [
        [
          :start_live_activity,
          {
            content_state: {
              title: "Benchmark Run",
              type: ActivitySmith::LiveActivities::TYPE_TIMER,
              subtitle: "sampling performance",
              color: "cyan",
              duration_seconds: 300,
              counts_down: true
            }
          },
          {}
        ],
        [
          :update_live_activity,
          {
            activity_id: "act-1",
            content_state: {
              title: "Benchmark Run",
              type: ActivitySmith::LiveActivities::TYPE_TIMER,
              subtitle: "complete",
              color: "cyan"
            }
          },
          {}
        ]
      ],
      api.calls
    )
  end

  def test_live_activities_support_stats_payloads
    api = FakeLiveApi.new
    resource = ActivitySmith::LiveActivities.new(api)

    payload = {
      content_state: {
        title: "Sales",
        subtitle: "last hour",
        type: ActivitySmith::LiveActivities::TYPE_STATS,
        metrics: [
          { label: "Revenue", value: "$2430", color: "blue" },
          { label: "Orders", value: "37", color: "green" },
          { label: "Conversion", value: "4.8%", color: "magenta" }
        ]
      }
    }

    resource.start(payload)

    assert_equal(
      [
        [:start_live_activity, payload, {}]
      ],
      api.calls
    )
  end

  def test_live_activities_support_alert_helpers
    api = FakeLiveApi.new
    resource = ActivitySmith::LiveActivities.new(api)

    state = ActivitySmith::LiveActivities.content_state(
      title: "Reactivation",
      type: ActivitySmith::LiveActivities::TYPE_ALERT,
      message: "Lumen came back after 2 weeks",
      icon: ActivitySmith::LiveActivities.alert_icon("cloud.sun", color: "yellow"),
      badge: ActivitySmith::LiveActivities.alert_badge("Customer", color: "magenta"),
      color: "red"
    )
    payload = { content_state: state }

    resource.stream("customer-ops", payload)

    assert_equal(
      [
        [
          :reconcile_live_activity_stream,
          "customer-ops",
          {
            content_state: {
              title: "Reactivation",
              type: ActivitySmith::LiveActivities::TYPE_ALERT,
              message: "Lumen came back after 2 weeks",
              color: "red",
              icon: { symbol: "cloud.sun", color: "yellow" },
              badge: { title: "Customer", color: "magenta" }
            }
          },
          {}
        ]
      ],
      api.calls
    )
  end

  def test_live_activities_support_icon_and_badge_on_non_alert_types
    api = FakeLiveApi.new
    resource = ActivitySmith::LiveActivities.new(api)

    resource.stream(
      "prod-web-1",
      content_state: ActivitySmith::LiveActivities.content_state(
        title: "Server Health",
        subtitle: "prod-web-1",
        type: ActivitySmith::LiveActivities::TYPE_METRICS,
        icon: ActivitySmith::LiveActivities.alert_icon("server.rack", color: "blue"),
        metrics: [{ label: "CPU", value: 18, unit: "%" }]
      )
    )
    resource.stream(
      "nightly-database-backup",
      content_state: ActivitySmith::LiveActivities.content_state(
        title: "Nightly Database Backup",
        subtitle: "verify restore",
        type: ActivitySmith::LiveActivities::TYPE_PROGRESS,
        badge: ActivitySmith::LiveActivities.alert_badge("S3", color: "cyan"),
        percentage: 62
      )
    )

    assert_equal(
      [
        [
          :reconcile_live_activity_stream,
          "prod-web-1",
          {
            content_state: {
              title: "Server Health",
              subtitle: "prod-web-1",
              type: ActivitySmith::LiveActivities::TYPE_METRICS,
              icon: { symbol: "server.rack", color: "blue" },
              metrics: [{ label: "CPU", value: 18, unit: "%" }]
            }
          },
          {}
        ],
        [
          :reconcile_live_activity_stream,
          "nightly-database-backup",
          {
            content_state: {
              title: "Nightly Database Backup",
              subtitle: "verify restore",
              type: ActivitySmith::LiveActivities::TYPE_PROGRESS,
              badge: { title: "S3", color: "cyan" },
              percentage: 62
            }
          },
          {}
        ]
      ],
      api.calls
    )
  end

  def test_live_activities_stream_sends_app_url_and_dismiss_after_action
    api = FakeLiveApi.new
    resource = ActivitySmith::LiveActivities.new(api)
    action = {
      title: "Open Claude",
      type: "open_url",
      url: "claude://code",
      dismiss_after_action: true
    }

    resource.stream("agent-review", { content_state: { title: "Review Ready", type: "alert" }, action: action })

    request = api.calls.last[2]
    sent_action = request.is_a?(Hash) ? request[:action] : request.action
    sent_action = sent_action.to_hash if sent_action.respond_to?(:to_hash)
    assert_equal "claude://code", sent_action[:url]
    assert_equal true, sent_action[:dismiss_after_action]
    assert OpenapiClient::LiveActivityAction.build_from_hash(action).dismiss_after_action
  end

  def test_live_activities_stream_short_and_legacy_methods
    api = FakeLiveApi.new
    resource = ActivitySmith::LiveActivities.new(api)

    stream_payload = {
      content_state: {
        title: "Server Health",
        subtitle: "prod-web-1",
        type: "metrics",
        metrics: [
          { label: "CPU", value: 9, unit: "%" },
          { label: "MEM", value: 45, unit: "%" }
        ]
      },
      channels: ["ops"]
    }
    end_payload = {
      content_state: {
        title: "Server Health",
        subtitle: "prod-web-1",
        type: "metrics",
        metrics: [
          { label: "CPU", value: 7, unit: "%" },
          { label: "MEM", value: 38, unit: "%" }
        ]
      }
    }

    resource.stream("prod-web-1", stream_payload)
    resource.reconcile_live_activity_stream("prod-web-1", stream_payload)
    resource.end_stream("prod-web-1", end_payload)
    resource.end_live_activity_stream("prod-web-1", end_payload)

    expected_stream_payload = {
      content_state: stream_payload[:content_state],
      target: { channels: ["ops"] }
    }

    assert_equal(
      [
        [:reconcile_live_activity_stream, "prod-web-1", expected_stream_payload, {}],
        [:reconcile_live_activity_stream, "prod-web-1", expected_stream_payload, {}],
        [
          :end_live_activity_stream,
          "prod-web-1",
          { live_activity_stream_delete_request: end_payload }
        ],
        [
          :end_live_activity_stream,
          "prod-web-1",
          { live_activity_stream_delete_request: end_payload }
        ]
      ],
      api.calls
    )
  end

  def test_metrics_short_and_legacy_methods
    api = FakeMetricsApi.new
    resource = ActivitySmith::Metrics.new(api)

    resource.update("deploy.success_rate", 99.9, timestamp: "2026-05-03T12:30:00.000Z")
    resource.update("prod.status", { value: "healthy" })
    resource.update_metric_value("deploy.success_rate", { value: 42 })

    assert_equal(
      [
        [
          :update_metric_value,
          "deploy.success_rate",
          { value: 99.9, timestamp: "2026-05-03T12:30:00.000Z" },
          {}
        ],
        [:update_metric_value, "prod.status", { value: "healthy" }, {}],
        [:update_metric_value, "deploy.success_rate", { value: 42 }, {}]
      ],
      api.calls
    )
  end

  def test_live_activities_pass_action_payloads_through
    api = FakeLiveApi.new
    resource = ActivitySmith::LiveActivities.new(api)

    start_payload = {
      content_state: {
        title: "Deploying payments-api",
        subtitle: "Running database migrations",
        number_of_steps: 5,
        current_step: 3,
        type: "segmented_progress"
      },
      action: {
        title: "Open Workflow",
        type: "open_url",
        url: "shortcuts://run-shortcut?name=Deploy%20Status"
      },
      secondary_action: {
        title: "Deny",
        type: "webhook",
        url: "https://ops.example.com/hooks/deploy/deny"
      }
    }

    update_payload = {
      activity_id: "act-1",
      content_state: {
        title: "Reindexing product search",
        subtitle: "Shard 7 of 12",
        number_of_steps: 12,
        current_step: 7
      },
      action: {
        title: "Pause Reindex",
        type: "webhook",
        url: "https://ops.example.com/hooks/search/reindex/pause",
        method: "POST",
        body: {
          job_id: "reindex-2026-03-19"
        }
      },
      secondary_action: {
        title: "Open Runbook",
        type: "open_url",
        url: "https://ops.example.com/runbooks/search-reindex"
      }
    }

    end_payload = {
      activity_id: "act-1",
      content_state: {
        title: "Deploying payments-api",
        subtitle: "Production rollout complete",
        number_of_steps: 5,
        current_step: 5
      },
      action: {
        title: "Open Workflow",
        type: "open_url",
        url: "shortcuts://run-shortcut?name=Deploy%20Status"
      },
      secondary_action: {
        title: "Archive",
        type: "webhook",
        url: "https://ops.example.com/hooks/deploy/archive"
      }
    }

    resource.start(start_payload)
    resource.update(update_payload)
    resource.end(end_payload)

    assert_equal(
      [
        [:start_live_activity, start_payload, {}],
        [:update_live_activity, update_payload, {}],
        [:end_live_activity, end_payload, {}]
      ],
      api.calls
    )
  end

  def test_passthrough_methods
    push_api = FakePushApi.new
    notifications = ActivitySmith::Notifications.new(push_api)
    assert_equal [:ok, 200, {}], notifications.send_push_notification_with_http_info({ title: "x" })

    live_api = FakeLiveApi.new
    live_activities = ActivitySmith::LiveActivities.new(live_api)
    assert_equal [:ok, 200, {}], live_activities.end_live_activity_with_http_info({ activity_id: "act-1" })
  end
end


require File.expand_path("../generated/activitysmith_openapi/models/live_activity_update_request", __dir__)
require File.expand_path("../generated/activitysmith_openapi/models/live_activity_end_request", __dir__)

class LegacyTagsTest < Minitest::Test
  def test_replacement_clearing_and_omission
    [:update, :end].each do |method|
      [nil, ["billing"], []].each do |tags|
        api = FakeLiveApi.new
        resource = ActivitySmith::LiveActivities.new(api)
        resource.public_send(method, activity_id: "activity-1", content_state: {title: "Job"}, tags: tags)
        request = api.calls.last[1]
        assert_equal !tags.nil?, request.key?(:tags)
        assert_equal tags, request[:tags] unless tags.nil?
        model_class = method == :update ? OpenapiClient::LiveActivityUpdateRequest : OpenapiClient::LiveActivityEndRequest
        model = model_class.new(request)
        serialized = model.to_hash
        assert_equal !tags.nil?, serialized.key?(:tags)
        assert_equal tags, serialized[:tags] unless tags.nil?
      end
    end
  end
end


class MetadataSerializationTest < Minitest::Test
  def test_metadata_keeps_scalar_values_and_empty_objects
    [:send, :start, :update, :end, :stream, :end_stream].each do |method|
      [nil, {}, {order: "382", ready: false, count: 0, empty: "", ratio: 1.25}].each do |metadata|
        api = method == :send ? FakePushApi.new : FakeLiveApi.new
        resource = method == :send ? ActivitySmith::Notifications.new(api) : ActivitySmith::LiveActivities.new(api)
        fields = method == :send ? {title: "Job"} : {activity_id: "a", content_state: {title: "Job"}}
        fields[:metadata] = metadata unless metadata.nil?
        [:stream, :end_stream].include?(method) ? resource.public_send(method, "job", **fields) : resource.public_send(method, **fields)
        request = api.calls.last[[:stream, :end_stream].include?(method) ? 2 : 1]
        request = request[:live_activity_stream_delete_request] if method == :end_stream
        serialized = JSON.parse(JSON.generate(request))
        assert_equal !metadata.nil?, serialized.key?("metadata")
        assert_equal JSON.parse(JSON.generate(metadata)), serialized["metadata"] unless metadata.nil?
      end
    end
  end
end

class ExternalPushURLsTest < Minitest::Test
  def test_custom_schemes_and_stream_end_tags
    ["http://example.com", "https://example.com", "shortcuts://run-shortcut?name=Test", "spotify://", "spotify:track:123"].each do |url|
      model = OpenapiClient::PushNotificationRequest.new(title: "Job", redirection: url)
      assert model.valid?
      assert_equal url, model.to_hash[:redirection]
    end
    [nil, [], ["finished"]].each do |tags|
      api = FakeLiveApi.new
      ActivitySmith::LiveActivities.new(api).end_stream("job", tags: tags, metadata: {})
      request = api.calls.last[2][:live_activity_stream_delete_request]
      assert_equal !tags.nil?, request.key?(:tags)
      assert_equal tags, request[:tags] unless tags.nil?
      assert_equal({}, request[:metadata])
    end
  end
end

class ValueSerializationTest < Minitest::Test
  def test_formatted_values_and_zero
    ["$1,240", "0007", "", 0, -12.75].each do |value|
      api = FakeLiveApi.new
      resource = ActivitySmith::LiveActivities.new(api)
      state = ActivitySmith::LiveActivities.content_state(title: "Revenue", type: ActivitySmith::LiveActivities::TYPE_VALUE, value: value)
      [:start, :update, :end, :stream, :end_stream].each do |method|
        request = { content_state: state }
        args = [:stream, :end_stream].include?(method) ? ["revenue", request] : [request]
        resource.public_send(method, *args)
        captured = api.calls.last
        payload = method == :stream ? captured[2] : method == :end_stream ? captured[2][:live_activity_stream_delete_request] : captured[1]
        body = JSON.parse(JSON.generate(payload))
        assert_equal value, body["content_state"]["value"]
      end
    end
  end
end
