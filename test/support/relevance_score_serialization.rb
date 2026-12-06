# frozen_string_literal: true

require_relative '../test_helper'
require 'json'

class RelevanceScoreSerializationTest < Minitest::Test
  CONTENT_STATE = { title: 'Deploy', type: 'progress', percentage: 50 }.freeze

  # Builds a real client whose shared ApiClient never touches the network.
  def mocked_client(captured)
    activitysmith = ActivitySmith::Client.new(api_key: 'mock-only')
    api_client = activitysmith.live_activities.instance_variable_get(:@api).api_client
    api_client.define_singleton_method(:call_api) do |http_method, path, opts = {}|
      request = build_request(http_method, path, opts)
      body = request.options[:body]
      captured << [http_method, path, body.nil? || body.empty? ? nil : JSON.parse(body)]
      [nil, 200, {}]
    end
    activitysmith
  end

  def test_start_update_and_stream_serialize_relevance_score
    captured = []
    live_activities = mocked_client(captured).live_activities

    live_activities.start(content_state: CONTENT_STATE, relevance_score: 80)
    live_activities.update(activity_id: 'la_1', content_state: CONTENT_STATE, relevance_score: 0)
    live_activities.stream('deploy-main', content_state: CONTENT_STATE, relevance_score: 90)

    assert_equal [80, 0, 90], captured.map { |(_method, _path, body)| body.fetch('relevance_score') }
  end

  def test_omitted_relevance_score_is_not_sent
    captured = []
    live_activities = mocked_client(captured).live_activities

    live_activities.start(content_state: CONTENT_STATE)
    live_activities.update(activity_id: 'la_1', content_state: CONTENT_STATE)
    live_activities.stream('deploy-main', content_state: CONTENT_STATE)

    captured.each { |(_method, _path, body)| refute body.key?('relevance_score') }
    assert_equal 3, captured.size
  end
end
