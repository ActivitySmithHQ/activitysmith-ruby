# frozen_string_literal: true

require_relative '../test_helper'
require 'json'
require 'time'
require 'date'

class ScheduledSendsTest < Minitest::Test
  SEND_AT = '2027-01-05T09:00:00.000Z'
  SEND_RESPONSE = '{"success":true,"notification_id":"pn_123","devices_notified":1,"timestamp":"2026-12-17T09:00:00Z"}'
  STREAM_RESPONSE = '{"success":true,"operation":"started","stream_key":"deploy","activity_id":"act_1"}'
  END_STREAM_RESPONSE = '{"success":true,"operation":"ended","stream_key":"deploy","activity_id":"act_1"}'
  SCHEDULED_SEND = '"schedule_id":"sch_1","kind":"%<kind>s","status":"%<status>s","status_reason":null,' \
                   '"send_at":"2027-01-05T09:00:00.000Z","stream_key":%<stream_key>s,"request":{"title":"Deploy"},' \
                   '"result":null,"created_at":"2026-12-17T09:00:00.000Z","finished_at":null'
  LIST_RESPONSE = format(
    '{"scheduled":[{' + SCHEDULED_SEND + '}],' \
    '"meta":{"total":3,"limit":1,"offset":0,"has_more":true,"next_offset":1},"server_time":"2026-12-17T09:00:01.000Z"}',
    kind: 'push_notification', status: 'scheduled', stream_key: 'null'
  )
  DETAIL_RESPONSE = format(
    '{' + SCHEDULED_SEND + ',"server_time":"2026-12-17T09:00:01.000Z"}',
    kind: 'push_notification', status: 'scheduled', stream_key: 'null'
  )
  CANCEL_RESPONSE = format(
    '{"success":true,' + SCHEDULED_SEND + '}',
    kind: 'push_notification', status: 'cancelled', stream_key: 'null'
  )

  def accepted_response(kind, stream_key)
    format(
      '{"success":true,"scheduled":true,' + SCHEDULED_SEND + ',"message":"Scheduled for 2027-01-05T09:00:00.000Z"}',
      kind: kind, status: 'scheduled', stream_key: stream_key.nil? ? 'null' : %("#{stream_key}")
    )
  end

  # Builds a real client whose shared ApiClient never touches the network.
  # Requests with send_at or send_in_seconds get a 202 with the scheduled send, like the API.
  def mocked_client(captured, scheduled_status: 202)
    activitysmith = ActivitySmith::Client.new(api_key: 'mock-only')
    api_client = activitysmith.scheduled.instance_variable_get(:@api).api_client
    test = self
    api_client.define_singleton_method(:call_api) do |http_method, path, opts = {}|
      request = build_request(http_method, path, opts)
      raw_body = request.options[:body]
      body = raw_body.nil? || raw_body.empty? ? nil : JSON.parse(raw_body)
      captured << {
        method: http_method,
        path: path,
        url: Typhoeus::EasyFactory.new(request).get.effective_url,
        body: body
      }
      timed = body.is_a?(Hash) && (body.key?('send_at') || body.key?('send_in_seconds'))
      status = 200
      json = case [http_method, path]
             in [:POST, '/push-notification']
               status = scheduled_status if timed
               timed ? test.accepted_response('push_notification', nil) : SEND_RESPONSE
             in [:PUT, %r{\A/live-activity/stream/}]
               status = scheduled_status if timed
               timed ? test.accepted_response('live_activity_stream_set', 'deploy') : STREAM_RESPONSE
             in [:DELETE, %r{\A/live-activity/stream/}]
               status = scheduled_status if timed
               timed ? test.accepted_response('live_activity_stream_end', 'deploy') : END_STREAM_RESPONSE
             in [:GET, '/scheduled'] then LIST_RESPONSE
             in [:GET, %r{\A/scheduled/}] then DETAIL_RESPONSE
             in [:DELETE, %r{\A/scheduled/}] then CANCEL_RESPONSE
             end
      response = Struct.new(:body, :headers).new(json, { 'Content-Type' => 'application/json' })
      [deserialize(response, opts[:return_type]), status, {}]
    end
    activitysmith
  end

  def assert_scheduled_send(result, kind, stream_key = nil)
    assert_instance_of OpenapiClient::ScheduledSendAcceptedResponse, result
    assert_equal true, result.scheduled
    assert_equal 'sch_1', result.schedule_id
    assert_equal kind, result.kind
    assert_equal 'scheduled', result.status
    assert_equal Time.utc(2027, 1, 5, 9), result.send_at
    stream_key.nil? ? assert_nil(result.stream_key) : assert_equal(stream_key, result.stream_key)
  end

  def test_send_with_send_at_returns_the_scheduled_send
    local_time = Time.new(2027, 1, 5, 10, 0, 0, '+01:00')
    fields = { title: 'Deploy finished', channels: ['ops'] }
    calls = {
      time_keywords: ->(n) { n.send(**fields, send_at: local_time) },
      hash: ->(n) { n.send(fields.merge(send_at: local_time)) },
      string_keys: ->(n) { n.send({ 'title' => 'Deploy finished', 'channels' => ['ops'], 'send_at' => local_time }) },
      date_time: ->(n) { n.send(**fields, send_at: DateTime.new(2027, 1, 5, 10, 0, 0, '+01:00')) },
      string: ->(n) { n.send(**fields, send_at: SEND_AT) },
      model: lambda { |n|
        n.send(OpenapiClient::PushNotificationRequest.new(title: 'Deploy finished', target: { channels: ['ops'] }, send_at: local_time))
      },
      legacy_alias: ->(n) { n.send_push_notification(fields.merge(send_at: local_time)) }
    }
    calls.each do |name, call|
      captured = []
      result = call.call(mocked_client(captured).notifications)

      assert_equal 1, captured.length, name
      assert_equal :POST, captured.first[:method]
      assert_equal 'https://activitysmith.com/api/push-notification', captured.first[:url]
      assert_equal(
        { 'title' => 'Deploy finished', 'target' => { 'channels' => ['ops'] }, 'send_at' => SEND_AT },
        captured.first[:body],
        name
      )
      assert_scheduled_send(result, 'push_notification')
    end
    assert_equal 10, local_time.hour, 'send_at Time must not be changed in place'
    refute local_time.utc?
  end

  def test_send_with_send_in_seconds_returns_the_scheduled_send
    captured = []
    result = mocked_client(captured).notifications.send(title: 'Stand up', send_in_seconds: 300)

    assert_equal [{ 'title' => 'Stand up', 'send_in_seconds' => 300 }], captured.map { |call| call[:body] }
    assert_scheduled_send(result, 'push_notification')
  end

  def test_send_without_timing_is_unchanged
    captured = []
    result = mocked_client(captured).notifications.send(title: 'Now')

    assert_equal [{ 'title' => 'Now' }], captured.map { |call| call[:body] }
    assert_instance_of OpenapiClient::PushNotificationResponse, result
    assert_equal 'pn_123', result.notification_id
  end

  def test_timing_with_a_200_keeps_the_normal_response
    captured = []
    result = mocked_client(captured, scheduled_status: 200).notifications.send(title: 'Now', send_in_seconds: 60)

    assert_instance_of OpenapiClient::PushNotificationResponse, result
  end

  def test_stream_with_timing_returns_the_scheduled_send
    content_state = { title: 'Deploy', type: 'segmented_progress', number_of_steps: 3, current_step: 2 }
    [
      ->(l) { l.stream('deploy', content_state: content_state, send_in_seconds: 600) },
      ->(l) { l.stream('deploy', { content_state: content_state, send_in_seconds: 600 }) },
      ->(l) { l.reconcile_live_activity_stream('deploy', { content_state: content_state, send_in_seconds: 600 }) }
    ].each do |call|
      captured = []
      result = call.call(mocked_client(captured).live_activities)

      assert_equal 1, captured.length
      assert_equal :PUT, captured.first[:method]
      assert_equal 'https://activitysmith.com/api/live-activity/stream/deploy', captured.first[:url]
      assert_equal(
        { 'content_state' => JSON.parse(JSON.generate(content_state)), 'send_in_seconds' => 600 },
        captured.first[:body]
      )
      assert_scheduled_send(result, 'live_activity_stream_set', 'deploy')
    end
  end

  def test_stream_without_timing_is_unchanged
    captured = []
    result = mocked_client(captured).live_activities.stream('deploy', content_state: { title: 'Deploy', type: 'progress', percentage: 50 })

    assert_instance_of OpenapiClient::LiveActivityStreamPutResponse, result
    assert_equal 'act_1', result.activity_id
  end

  def test_end_stream_with_timing_returns_the_scheduled_send
    [
      ->(l) { l.end_stream('deploy', send_at: Time.utc(2027, 1, 5, 9)) },
      ->(l) { l.end_stream('deploy', { send_at: SEND_AT }) },
      ->(l) { l.end_live_activity_stream('deploy', { send_at: Time.utc(2027, 1, 5, 9) }) }
    ].each do |call|
      captured = []
      result = call.call(mocked_client(captured).live_activities)

      assert_equal 1, captured.length
      assert_equal :DELETE, captured.first[:method]
      assert_equal 'https://activitysmith.com/api/live-activity/stream/deploy', captured.first[:url]
      assert_equal({ 'send_at' => SEND_AT }, captured.first[:body])
      assert_scheduled_send(result, 'live_activity_stream_end', 'deploy')
    end
  end

  def test_end_stream_without_request_is_unchanged
    captured = []
    result = mocked_client(captured).live_activities.end_stream('deploy')

    assert_nil captured.first[:body]
    assert_instance_of OpenapiClient::LiveActivityStreamDeleteResponse, result
  end

  def test_both_timing_fields_raise_before_any_request
    captured = []
    activitysmith = mocked_client(captured)
    content_state = { title: 'Deploy', type: 'progress', percentage: 50 }
    [
      -> { activitysmith.notifications.send(title: 'x', send_at: SEND_AT, send_in_seconds: 60) },
      -> { activitysmith.notifications.send({ 'title' => 'x', 'send_at' => Time.now, 'send_in_seconds' => 60 }) },
      -> { activitysmith.notifications.send_push_notification(title: 'x', send_at: SEND_AT, send_in_seconds: 60) },
      -> { activitysmith.live_activities.stream('deploy', content_state: content_state, send_at: SEND_AT, send_in_seconds: 60) },
      -> { activitysmith.live_activities.end_stream('deploy', send_at: SEND_AT, send_in_seconds: 60) }
    ].each do |call|
      error = assert_raises(ArgumentError, &call)
      assert_equal 'ActivitySmith: send either send_at or send_in_seconds, not both', error.message
    end
    assert_empty captured
  end

  def test_send_at_rejects_a_date_without_time
    captured = []
    error = assert_raises(ArgumentError) do
      mocked_client(captured).notifications.send(title: 'x', send_at: Date.new(2027, 1, 5))
    end
    assert_equal 'ActivitySmith: send_at needs a time with a time zone, not only a date', error.message
    assert_empty captured
  end

  def test_list_sends_query_and_parses_response
    captured = []
    scheduled = mocked_client(captured).scheduled

    result = scheduled.list
    scheduled.list(status: :scheduled, kind: 'live_activity_stream_set', stream_key: 'deploy', limit: 1, offset: 2)
    scheduled.list_scheduled_sends(status: 'sent', limit: 10)

    assert_equal(
      [
        'https://activitysmith.com/api/scheduled',
        'https://activitysmith.com/api/scheduled?status=scheduled&kind=live_activity_stream_set&stream_key=deploy&limit=1&offset=2',
        'https://activitysmith.com/api/scheduled?status=sent&limit=10'
      ],
      captured.map { |call| call[:url] }
    )
    assert(captured.all? { |call| call[:method] == :GET && call[:body].nil? })
    assert_instance_of OpenapiClient::ScheduledSendListResponse, result
    assert_equal 'sch_1', result.scheduled.first.schedule_id
    assert_equal 'Deploy', result.scheduled.first.request[:title]
    assert_equal true, result.meta.has_more
    assert_equal 1, result.meta.next_offset
  end

  def test_send_to_team_members_now_and_scheduled
    users = ['alex@example.com', 'sam@example.com']
    calls = {
      now: ->(n) { n.send(title: 'Deploy finished', users: users) },
      explicit_target: ->(n) { n.send(title: 'Deploy finished', target: { users: users }) },
      model: lambda { |n|
        n.send(OpenapiClient::PushNotificationRequest.new(title: 'Deploy finished', target: OpenapiClient::ChannelTarget.new(users: users)))
      },
      send_at: ->(n) { n.send(title: 'Deploy finished', users: users, send_at: SEND_AT) },
      send_in_seconds: ->(n) { n.send(title: 'Deploy finished', users: users, send_in_seconds: 300) }
    }
    calls.each do |name, call|
      captured = []
      result = call.call(mocked_client(captured).notifications)

      assert_equal 1, captured.length, name
      assert_equal 'https://activitysmith.com/api/push-notification', captured.first[:url]
      body = captured.first[:body]
      assert_equal({ 'users' => users }, body['target'], name)
      refute body.key?('users'), name
      if name.to_s.start_with?('send_')
        assert_scheduled_send(result, 'push_notification')
      else
        assert_instance_of OpenapiClient::PushNotificationResponse, result, name
      end
    end
  end

  def test_users_with_channels_raise_before_any_request
    captured = []
    notifications = mocked_client(captured).notifications
    error = assert_raises(ArgumentError) do
      notifications.send(
        OpenapiClient::PushNotificationRequest.new(
          title: 'x',
          target: OpenapiClient::ChannelTarget.new(users: ['alex@example.com'], channels: ['ops']),
          send_at: SEND_AT
        )
      )
    end
    assert_equal 'ActivitySmith: send either channels or users, not both', error.message

    error = assert_raises(ArgumentError) do
      notifications.send(title: 'x', users: [], send_at: SEND_AT)
    end
    assert_equal 'ActivitySmith: users must contain at least one email', error.message
    assert_empty captured
  end

  def test_get_and_cancel_and_aliases
    captured = []
    scheduled = mocked_client(captured).scheduled

    [:get, :get_scheduled_send].each do |method|
      result = scheduled.public_send(method, 'sch_1')
      assert_instance_of OpenapiClient::ScheduledSendDetailResponse, result
      assert_equal 'sch_1', result.schedule_id
      assert_equal 'scheduled', result.status
      refute_nil result.server_time
    end
    [:cancel, :cancel_scheduled_send].each do |method|
      result = scheduled.public_send(method, 'sch_1')
      assert_instance_of OpenapiClient::ScheduledSendCancelResponse, result
      assert_equal true, result.success
      assert_equal 'cancelled', result.status
    end

    assert_equal(
      [
        [:GET, 'https://activitysmith.com/api/scheduled/sch_1'],
        [:GET, 'https://activitysmith.com/api/scheduled/sch_1'],
        [:DELETE, 'https://activitysmith.com/api/scheduled/sch_1'],
        [:DELETE, 'https://activitysmith.com/api/scheduled/sch_1']
      ],
      captured.map { |call| [call[:method], call[:url]] }
    )
    assert(captured.all? { |call| call[:body].nil? })
  end
end
