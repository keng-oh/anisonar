class Song < ApplicationRecord
  include HumanEditable

  belongs_to :artist
  belongs_to :album, optional: true
  belongs_to :created_by_user, class_name: "User", optional: true
  has_many :anime_songs, dependent: :destroy
  has_many :animes, through: :anime_songs
  has_many :series_songs, dependent: :destroy
  has_many :anime_series, through: :series_songs
  has_many :platform_links, dependent: :destroy
  has_many :platform_link_attempts, dependent: :destroy
  has_many :attribution_decisions, dependent: :destroy

  delegate :name, :image_url, :release_date, to: :album, prefix: true, allow_nil: true

  validates :title, presence: true

  scope :search, ->(q) { joins(:artist).where("songs.title ILIKE :q OR artists.name ILIKE :q", q: "%#{sanitize_sql_like(q)}%") }
  scope :by_song_type, ->(type) {
    where(id: AnimeSong.where(song_type: type).select(:song_id))
      .or(where(id: SeriesSong.where(song_type: type).select(:song_id)))
  }

  # 紐づいたアニメのタイトル、紐づいたシリーズの名前、そのシリーズに属するアニメのタイトルのどれかに部分一致する曲
  scope :by_anime_title, ->(q) {
    animes = Anime.search(q)
    series_ids = AnimeSeries.search(q)
                            .or(AnimeSeries.where(id: animes.select(:anime_series_id)))
                            .select(:id)

    where(id: AnimeSong.where(anime_id: animes.select(:id)).select(:song_id))
      .or(where(id: SeriesSong.where(anime_series_id: series_ids).select(:song_id)))
  }

  # 曲ごとに、紐づいたアニメと紐づいたシリーズに属するアニメの watchers_count の最大値で並べる。紐づきの無い曲は最後
  scope :order_by_anime_popularity, -> {
    popularity = <<~SQL.squish
      (SELECT MAX(a.watchers_count) FROM animes a
        WHERE a.id IN (SELECT anime_id FROM anime_songs WHERE anime_songs.song_id = songs.id)
           OR a.anime_series_id IN (SELECT anime_series_id FROM series_songs WHERE series_songs.song_id = songs.id))
    SQL
    order(Arel.sql("#{popularity} DESC NULLS LAST"), created_at: :desc)
  }
  # 作品と同じシリーズの曲: シリーズの全作品の曲と、シリーズ共通の曲。シリーズが無ければその作品の曲
  scope :in_same_series_as, ->(anime) {
    songs = where(id: AnimeSong.where(anime_id: anime.same_series_anime_ids).select(:song_id))
    next songs unless anime.anime_series_id

    songs.or(where(id: SeriesSong.where(anime_series_id: anime.anime_series_id).select(:song_id)))
  }

  # 管理者が登録した曲（手での登録とアルバムの取り込み）。帰属先も曲名も人が決めたものなので、点検には出さない
  scope :registered_by_admin, -> { where(created_by_user_id: User.admin.select(:id)) }
  scope :spotify_unlinked, -> { where.not(id: PlatformLink.spotify.select(:song_id)) }
  scope :spotify_untried, -> { spotify_unlinked.where.not(id: PlatformLinkAttempt.spotify.select(:song_id)) }
  scope :spotify_not_found, -> { spotify_unlinked.where(id: PlatformLinkAttempt.spotify.select(:song_id)) }

  # 一覧で includes(:platform_links) 済みなら、曲ごとにクエリを発行しない
  def spotify_link
    return platform_links.find(&:spotify?) if platform_links.loaded?

    platform_links.find_by(platform: :spotify)
  end

  def spotify_url
    link = spotify_link
    "https://open.spotify.com/track/#{link.platform_track_id}" if link
  end
end
