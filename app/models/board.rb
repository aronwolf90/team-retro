class Board < ApplicationRecord
  # The default EasyRetro-style kanban board: the three columns are fixed.
  COLUMNS = [
    { key: :icebreaker, title: "Icebreaker", color: "teal" },
    { key: :how_is_everyone, title: "How is everyone?", color: "blue" },
    { key: :last_time, title: "From last retro", color: "orange" },
    { key: :went_well,    title: "Went Well",    color: "green"  },
    { key: :to_improve,   title: "To Improve",   color: "red"    },
    { key: :action_items, title: "Action Items", color: "purple" }
  ].freeze

  OPTIONAL_COLUMNS = %i[icebreaker how_is_everyone].freeze
  IMPORTABLE_LANES = %i[action_items last_time].freeze
  SORT_OPTIONS = %w[order votes author].freeze
  LANE_KEYS = COLUMNS.map { |c| c[:key].to_s }.freeze
  COLUMN_TITLE_MAX_LENGTH = 40
  TEAM_NAME_MAX_LENGTH = 60

  # Columns whose cards are hidden from everyone except their author.
  serialize :hidden_lanes, coder: JSON
  serialize :column_titles, coder: JSON

  # Optional board password. When set, only it opens the board, not the team password.
  has_secure_password validations: false
  attribute :remove_password, :boolean

  has_many :cards, dependent: :destroy
  has_many :votes, through: :cards
  has_many :reactions, through: :cards
  has_many :participants, dependent: :delete_all

  # Optional team label, used to group boards on the dashboard.
  normalizes :team_name, with: ->(name) { name.squish.presence }
  before_validation :reuse_team_name_spelling, if: :team_name_changed?

  validates :name, presence: true, length: { maximum: 120 }
  validates :team_name, length: { maximum: TEAM_NAME_MAX_LENGTH }
  validates :max_votes, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 99 }
  validates :sort_by, inclusion: { in: SORT_OPTIONS }
  validate { errors.add(:password, :password_too_long) if password.to_s.bytesize > ActiveModel::SecurePassword::MAX_PASSWORD_LENGTH_ALLOWED }

  before_save { self.password_digest = nil if remove_password }

  broadcasts_refreshes

  def self.team_names
    where.not(team_name: nil).distinct.pluck(:team_name).sort_by(&:downcase)
  end

  def columns
    all_columns.select { |column| !optional_column?(column) || self[column[:key]] }
  end

  def all_columns
    COLUMNS.map { |column| column.merge(title: column_title(column[:key])) }
  end

  def column_title(lane)
    column_titles[lane.to_s].presence || COLUMNS.find { |c| c[:key].to_s == lane.to_s }&.dig(:title)
  end

  def column_titles
    super || {}
  end

  def column_titles=(value)
    titles = column_titles.dup
    value.to_h.each do |lane, title|
      lane = lane.to_s
      next unless LANE_KEYS.include?(lane)
      title = title.to_s.squish.first(COLUMN_TITLE_MAX_LENGTH)
      if title.blank? || title == COLUMNS.find { |c| c[:key].to_s == lane }[:title]
        titles.delete(lane)
      else
        titles[lane] = title
      end
    end
    super(titles)
  end

  def reset_votes!
    Vote.where(card_id: cards.select(:id)).delete_all
    touch
  end

  def optional_column?(column)
    OPTIONAL_COLUMNS.include?(column[:key])
  end

  def password_protected?
    password_digest.present?
  end

  def import_sources(boards)
    boards.where.not(id: id).order(created_at: :desc)
  end

  # The newest earlier board of the same team, else the newest of any team.
  def default_import_source(sources)
    sources.find_by(team_name: team_name) || sources.first
  end

  def import_candidates
    IMPORTABLE_LANES.index_with { |lane| cards_in(lane).to_a }
  end

  def import_action_items_from(source)
    import_cards_from(source, source.cards_in(:action_items).map(&:id))
  end

  def import_cards_from(source, card_ids)
    ids = Array(card_ids).map(&:to_i)
    selected = source.import_candidates.values.flatten.select { |card| ids.include?(card.id) }
    selected.each do |card|
      cards.create!(lane: :last_time, content: card.full_content, author_name: card.author_name)
    end
    selected.size
  end

  def hidden_lanes
    super || []
  end

  def hidden_lanes=(value)
    super(Array(value).map(&:to_s).select { |lane| LANE_KEYS.include?(lane) }.uniq)
  end

  def lane_hidden?(lane)
    hidden_lanes.include?(lane.to_s)
  end

  def toggle_lane_hidden!(lane)
    lane = lane.to_s
    update!(hidden_lanes: lane_hidden?(lane) ? hidden_lanes - [ lane ] : hidden_lanes + [ lane ])
  end

  def any_lane_hidden?
    hidden_lanes.any?
  end

  # Top-level cards (merged cards live under their parent).
  def root_cards
    cards.where(parent_id: nil)
  end

  def cards_in(column_key)
    scope = root_cards.where(lane: column_key)
      .select("cards.*, (SELECT COUNT(*) FROM votes WHERE votes.card_id = cards.id) AS votes_count")
      .includes(:votes, :reactions, children: [ :votes, :reactions ])
    case sort_by
    when "votes"
      scope.order(Arel.sql("votes_count DESC"), :position, :created_at)
    when "author"
      scope.select("MIN(cards.position) OVER (PARTITION BY LOWER(COALESCE(cards.author_name, ''))) AS author_first_position")
        .order(Arel.sql("COALESCE(cards.author_name, '') = ''"), Arel.sql("author_first_position"), Arel.sql("LOWER(cards.author_name)"), :position, :created_at)
    else
      scope.order(:position, :created_at)
    end
  end

  def votes_used_by(voter_token)
    votes.where(voter_token: voter_token).count
  end

  def votes_left_for(voter_token)
    [ max_votes - votes_used_by(voter_token), 0 ].max
  end

  def join!(user_token, user_name)
    participants.find_or_create_by!(user_token: user_token) do |participant|
      participant.assign_attributes(user_name: user_name, last_seen_at: Time.current)
    end.tap do |participant|
      participant.user_name = user_name
      participant.last_seen_at = Time.current unless participant.online?
      participant.save! if participant.changed?
    end
  end

  def reset_ready!
    participants.update_all(ready: false)
    touch
  end

  def timer_running?
    timer_ends_at.present? && timer_ends_at > Time.current
  end

  def timer_finished?
    timer_ends_at.present? && timer_ends_at <= Time.current
  end

  private

  # "payments" joins the existing "Payments" team instead of starting a second one.
  def reuse_team_name_spelling
    return if team_name.nil?
    self.team_name = Board.where.not(id: id).where("LOWER(team_name) = LOWER(?)", team_name).pick(:team_name) || team_name
  end
end
