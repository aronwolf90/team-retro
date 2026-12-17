class BoardChannel < Turbo::StreamsChannel
  periodically :mark_seen, every: 15.seconds

  def subscribed
    super
    @participant = Participant.find_signed(params[:participant])
    mark_seen
  end

  def unsubscribed
    return unless @participant
    ParticipantLeftJob.set(wait: Participant::PRESENCE_TIMEOUT + 1.second).perform_later(@participant)
  end

  private

  def mark_seen
    Participant.where(id: @participant).update_all(last_seen_at: Time.current) if @participant
  end
end
