require "test_helper"

class BoardChannelTest < ActionCable::Channel::TestCase
  include ActiveJob::TestHelper

  setup do
    @board = Board.create!(name: "Retro")
    @participant = @board.participants.create!(user_token: "bob", user_name: "Bob", last_seen_at: 5.minutes.ago)
  end

  test "keeps the participant online and refreshes the board after they leave" do
    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name(@board), participant: @participant.signed_id
    assert subscription.confirmed?
    assert @participant.reload.online?

    assert_enqueued_with(job: ParticipantLeftJob, args: [ @participant ]) { unsubscribe }

    assert_no_changes -> { @board.reload.updated_at } do
      ParticipantLeftJob.perform_now(@participant)
    end
    travel 1.minute do
      assert_changes -> { @board.reload.updated_at } do
        ParticipantLeftJob.perform_now(@participant.reload)
      end
    end
  end

  test "rejects an unsigned stream name" do
    subscribe signed_stream_name: "bogus", participant: @participant.signed_id
    assert subscription.rejected?
  end
end
