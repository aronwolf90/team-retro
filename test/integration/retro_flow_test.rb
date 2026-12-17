require "test_helper"

class RetroFlowTest < ActionDispatch::IntegrationTest
  test "requires the team password" do
    get boards_path
    assert_redirected_to new_session_path

    post session_path, params: { password: "wrong", name: "Sam" }
    assert_response :unprocessable_entity

    post session_path, params: { password: "retro", name: "Sam" }
    assert_redirected_to root_path
    get boards_path
    assert_response :success
  end

  test "asks for a name when none is stored" do
    post session_path, params: { password: "retro", name: "" }
    get boards_path
    assert_select "dialog#name-dialog[data-modal-required]"

    patch profile_path, params: { name: "Sam" }
    get boards_path
    assert_select "dialog#name-dialog[data-modal-required]", count: 0
    assert_select "button", text: /Sam/
  end

  test "full retro: cards, votes, reactions, move, merge, timer, follow-up board" do
    login
    post boards_path, params: { board: { name: "Sprint 1", max_votes: 2 } }
    board = Board.last
    assert_redirected_to board

    post board_cards_path(board), params: { card: { lane: "went_well", content: "Shipped it" } }
    post board_cards_path(board), params: { card: { lane: "went_well", content: "Good pairing" } }
    post board_cards_path(board), params: { card: { lane: "to_improve", content: "Flaky CI" } }
    post board_cards_path(board), params: { card: { lane: "how_is_everyone", content: "Tired but fine" } }
    post board_cards_path(board), params: { card: { lane: "action_items", content: "Kim: investigate flaky specs" } }
    first, second, third = board.cards.order(:id).first(3)
    assert_equal "Sam", first.author_name

    # votes are capped by max_votes
    post card_votes_path(first)
    post card_votes_path(first)
    post card_votes_path(second)
    assert_equal 2, board.votes.count
    follow_redirect!
    assert_match "used all your 2 votes", flash[:alert]

    delete card_votes_path(first)
    assert_equal 1, first.votes.count

    post card_reactions_path(first, emoji: "🎉")
    post card_reactions_path(first, emoji: "🎉")
    assert_equal 0, first.reactions.count
    post card_reactions_path(first, emoji: "❤️")
    post card_reactions_path(first, emoji: "💩")
    assert_equal [ "❤️" ], first.reactions.pluck(:emoji)
    get board_path(board)
    assert_select ".reaction--mine[title='Sam']", text: /❤️\s*1/

    patch move_card_path(third), params: { column: "went_well", position: 0 }, as: :json
    assert_response :no_content
    assert_equal %w[Flaky\ CI Shipped\ it Good\ pairing], board.cards_in(:went_well).map(&:content)

    post merge_card_path(second), params: { target_id: first.id }, as: :json
    assert_response :no_content
    assert_equal first.id, second.reload.parent_id

    post board_timer_path(board, minutes: 5)
    assert board.reload.timer_running?
    delete board_timer_path(board)
    assert_nil board.reload.timer_ends_at

    patch board_path(board), params: { board: { hidden_lanes: [ "", "to_improve" ], sort_by: "votes" } }
    assert_equal [ "to_improve" ], board.reload.hidden_lanes
    get board_path(board)
    assert_response :success
    assert_select ".banner", text: /To Improve/
    assert_select ".banner[data-controller=dismissible][data-dismissible-key-value=?] button[data-action='dismissible#dismiss']", "hidden-cards-hint:#{board.id}:to_improve"

    patch toggle_hidden_board_path(board, lane: "went_well")
    assert_equal %w[to_improve went_well], board.reload.hidden_lanes.sort
    patch toggle_hidden_board_path(board, lane: "to_improve")
    assert_equal %w[went_well], board.reload.hidden_lanes
    patch toggle_hidden_board_path(board, lane: "bogus")
    assert_equal %w[went_well], board.reload.hidden_lanes

    post boards_path, params: { board: { name: "Sprint 2" } }
    next_board = Board.last
    assert_empty next_board.cards
    get board_path(next_board)
    assert_select "#import-menu turbo-frame[src=?]", import_board_path(next_board)
    get import_board_path(next_board)
    assert_select "select option[selected]", text: /Sprint 1/
    assert_select "input[type=checkbox][name='card_ids[]'][checked]", count: 1
    assert_select ".import-picker__card", text: /Kim: investigate flaky specs/
    carried = board.cards.create!(lane: :last_time, content: "Carried over")
    get import_board_path(next_board)
    assert_select "input[name='card_ids[]'][value=?]:not([checked])", carried.id.to_s
    assert_select "input[name='card_ids[]'][checked]", count: 1
    carried.destroy
    post import_action_items_board_path(next_board), params: { source_board_id: board.id }
    follow_redirect!
    assert_match "Select at least one card", flash[:alert]
    action_item = board.cards.find_by!(content: "Kim: investigate flaky specs")
    post import_action_items_board_path(next_board), params: { source_board_id: board.id, card_ids: [ action_item.id, first.id ] }
    follow_redirect!
    assert_match "Imported 1 card from “Sprint 1”", flash[:notice]
    assert_equal [ "Kim: investigate flaky specs" ], next_board.cards_in(:last_time).map(&:content)
    post import_action_items_board_path(next_board), params: { source_board_id: next_board.id }
    assert_response :not_found
    next_board.destroy

    delete board_path(board)
    assert_equal 0, Board.count
  end

  test "the icebreaker column is optional per board" do
    login
    post boards_path, params: { board: { name: "Retro" } }
    board = Board.last
    get board_path(board)
    assert_select "[data-column=icebreaker]", count: 0

    patch board_path(board), params: { board: { icebreaker: "1" } }
    post board_cards_path(board), params: { card: { lane: "icebreaker", content: "Favourite snack?" } }
    get board_path(board)
    assert_select "section[data-column=icebreaker] .card__text", text: "Favourite snack?"
  end

  test "the how is everyone column is on by default and can be turned off" do
    login
    post boards_path, params: { board: { name: "Retro" } }
    board = Board.last
    assert board.how_is_everyone?
    get board_path(board)
    assert_select "section[data-column=how_is_everyone]", count: 1

    patch board_path(board), params: { board: { how_is_everyone: "0" } }
    get board_path(board)
    assert_select "section[data-column=how_is_everyone]", count: 0
    assert_select "section[data-column=went_well]", count: 1
  end

  test "hidden columns blur other people's cards but not your own or other columns" do
    login
    board = Board.create!(name: "Retro", hidden_lanes: [ "went_well" ])
    board.cards.create!(lane: :went_well, content: "Secret from Bob", author_token: "someone-else")
    board.cards.create!(lane: :to_improve, content: "Visible from Bob", author_token: "someone-else")
    post board_cards_path(board), params: { card: { lane: "went_well", content: "My own card" } }

    get board_path(board)
    assert_select ".card--hidden", count: 1
    assert_no_match "Secret from Bob", response.body
    assert_match "Visible from Bob", response.body
    assert_match "My own card", response.body
  end

  test "new boards hide the brainstorming columns by default, existing boards keep their setting" do
    login
    get new_board_path
    assert_select "input[name='board[hidden_lanes][]'][checked]", count: 3
    %w[how_is_everyone went_well to_improve].each do |lane|
      assert_select "input[name='board[hidden_lanes][]'][value=?][checked]", lane
    end

    board = Board.create!(name: "Retro")
    get edit_board_path(board)
    assert_select "input[name='board[hidden_lanes][]'][checked]", count: 0
  end

  test "copying a card includes merged cards but never hidden ones" do
    login
    board = Board.create!(name: "Retro")
    post board_cards_path(board), params: { card: { lane: "went_well", content: "Mine" } }
    card = board.cards.last
    card.merge!(board.cards.create!(lane: :went_well, content: "From Bob", author_token: "someone-else"))

    get board_path(board)
    assert_equal "Mine\n\nFrom Bob", css_select("[data-clipboard-text-value]").sole["data-clipboard-text-value"]

    board.update!(hidden_lanes: [ "went_well" ])
    get board_path(board)
    assert_equal "Mine", css_select("[data-clipboard-text-value]").sole["data-clipboard-text-value"]
    assert_no_match "From Bob", response.body
  end

  test "resetting votes removes every vote on the board" do
    login
    board = Board.create!(name: "Retro", max_votes: 3)
    card = board.cards.create!(lane: :went_well, content: "Nice")
    other_board_card = Board.create!(name: "Other").cards.create!(lane: :went_well, content: "Keep")
    card.votes.create!(voter_token: "someone-else")
    post card_votes_path(card)
    other_board_card.votes.create!(voter_token: "someone-else")

    delete reset_votes_board_path(board)
    assert_redirected_to board
    assert_equal 0, board.votes.count
    assert_equal 1, other_board_card.votes.count
    follow_redirect!
    assert_select ".votes-left strong", text: "3"
  end

  test "board and column titles can be renamed" do
    login
    board = Board.create!(name: "Retro")

    patch board_path(board), params: { board: { name: "Sprint 42" } }
    assert_equal "Sprint 42", board.reload.name

    patch board_path(board), params: { board: { column_titles: { went_well: "  Wins  ", bogus: "Nope" } } }
    patch board_path(board), params: { board: { column_titles: { to_improve: "Pains" } } }
    assert_equal({ "went_well" => "Wins", "to_improve" => "Pains" }, board.reload.column_titles)
    get board_path(board)
    assert_select "section[data-column=went_well] .column__title", text: "Wins"
    assert_select "section[data-column=to_improve] .column__title", text: "Pains"
    assert_select "section[data-column=action_items] .column__title", text: "Action Items"

    patch board_path(board), params: { board: { column_titles: { went_well: "" } } }
    assert_equal({ "to_improve" => "Pains" }, board.reload.column_titles)
    assert_equal "Went Well", board.column_title(:went_well)
  end

  test "a new board can start with the action items of an earlier board" do
    login
    older = Board.create!(name: "Sprint 1", created_at: 2.weeks.ago)
    older.cards.create!(lane: :action_items, content: "Old item")
    latest = Board.create!(name: "Sprint 2", created_at: 1.week.ago)
    todo = latest.cards.create!(lane: :action_items, content: "Fix CI", author_name: "Kim")
    todo.merge!(latest.cards.create!(lane: :action_items, content: "Also flaky specs"))
    latest.cards.create!(lane: :went_well, content: "Not an action item")
    Board.create!(name: "Locked", password: "pw").cards.create!(lane: :action_items, content: "Secret")

    get new_board_path
    assert_select "select[name=import_from_board_id] option[selected]", text: /Sprint 2/
    assert_select "select[name=import_from_board_id] option", text: /Locked/, count: 0

    post boards_path, params: { board: { name: "Sprint 3" }, import_from_board_id: latest.id }
    board = Board.last
    follow_redirect!
    assert_match "Board created with 1 action item from “Sprint 2”", flash[:notice]
    assert_equal [ "Fix CI\n\nAlso flaky specs" ], board.cards_in(:last_time).map(&:content)
    assert_equal "Kim", board.cards_in(:last_time).first.author_name
    assert_equal 1, board.cards.count

    post boards_path, params: { board: { name: "Sprint 4" }, import_from_board_id: "" }
    assert_empty Board.last.cards
  end

  test "a new board cannot import from a board the user cannot open" do
    login
    locked = Board.create!(name: "Locked", password: "pw")
    locked.cards.create!(lane: :action_items, content: "Secret")

    assert_no_difference "Board.count" do
      post boards_path, params: { board: { name: "Sneaky" }, import_from_board_id: locked.id }
    end
    assert_response :not_found
  end

  test "everyone on the board can mark themselves as ready" do
    login
    board = Board.create!(name: "Retro")
    bob = board.participants.create!(user_token: "bob", user_name: "Bob", last_seen_at: Time.current)
    board.participants.create!(user_token: "gone", user_name: "Gone", last_seen_at: 5.minutes.ago)
    board.participants.create!(user_token: "nameless", last_seen_at: Time.current)

    post board_readiness_path(board)
    follow_redirect!
    assert_select ".readiness__count", text: "1 / 2 ready"
    assert_select "[data-readiness-all-ready-value=false]"

    bob.update!(ready: true)
    get board_path(board)
    assert_select ".readiness__count", text: "2 / 2 ready"
    assert_select "[data-readiness-all-ready-value=true]"
    assert_select ".banner--success"

    delete board_readiness_path(board)
    follow_redirect!
    assert_select ".readiness__count", text: "1 / 2 ready"

    delete reset_ready_board_path(board)
    follow_redirect!
    assert_select ".readiness__count", text: "0 / 2 ready"
  end

  test "viewing a board again does not touch it" do
    login
    board = Board.create!(name: "Retro")
    get board_path(board)

    assert_no_changes -> { board.reload.updated_at } do
      get board_path(board)
    end
  end

  private

  def login(name: "Sam")
    post session_path, params: { password: "retro", name: name }
  end
end
