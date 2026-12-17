class CreateParticipants < ActiveRecord::Migration[8.1]
  def change
    create_table :participants do |t|
      t.references :board, null: false, foreign_key: true, index: false
      t.string :user_token, null: false
      t.string :user_name
      t.boolean :ready, default: false, null: false
      t.datetime :last_seen_at, null: false
      t.timestamps
      t.index [ :board_id, :user_token ], unique: true
    end
  end
end
