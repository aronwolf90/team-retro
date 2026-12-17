class ParticipantLeftJob < ApplicationJob
  discard_on ActiveJob::DeserializationError

  def perform(participant)
    participant.board.touch unless participant.online?
  end
end
