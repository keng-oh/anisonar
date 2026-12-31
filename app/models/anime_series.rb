class AnimeSeries < ApplicationRecord
  has_many :animes, dependent: :nullify
  has_many :series_songs, dependent: :destroy
  has_many :songs, through: :series_songs
  has_many :crawl_requests, dependent: :destroy
  has_many :attribution_requests, dependent: :destroy

  validates :name, presence: true

  scope :search, ->(q) { where("name ILIKE :q OR name_en ILIKE :q", q: "%#{sanitize_sql_like(q)}%") }
end
