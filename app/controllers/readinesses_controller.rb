class ReadinessesController < ApplicationController
  skip_before_action :require_login
  before_action :set_board
  before_action :require_board_access

  def create
    @board.join!(current_user_token, current_user_name).update!(ready: true)
    redirect_to @board, status: :see_other
  end

  def destroy
    @board.join!(current_user_token, current_user_name).update!(ready: false)
    redirect_to @board, status: :see_other
  end

  private

  def set_board
    @board = Board.find(params[:board_id])
  end
end
