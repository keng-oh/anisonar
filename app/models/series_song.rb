class SeriesSong < ApplicationRecord
  belongs_to :anime_series
  belongs_to :song

  enum :song_type, AnimeSong.song_types, prefix: :song

  validates :song_type, presence: true
end
