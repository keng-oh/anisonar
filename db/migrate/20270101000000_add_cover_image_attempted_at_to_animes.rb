class AddCoverImageAttemptedAtToAnimes < ActiveRecord::Migration[8.1]
  def change
    add_column :animes, :cover_image_attempted_at, :datetime
  end
end
