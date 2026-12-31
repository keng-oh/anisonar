class Anime < ApplicationRecord
  belongs_to :anime_series, optional: true
  has_many :anime_songs, dependent: :destroy
  has_many :songs, through: :anime_songs
  has_many :artists, foreign_key: :anime_id, dependent: :nullify, inverse_of: :anime
  has_many :crawl_requests, dependent: :destroy

  enum :media_type, { tv: 0, movie: 1, ova: 2, ona: 3, special: 4 }
  enum :status, { airing: 0, finished: 1 }

  validates :title, presence: true
  validates :media_type, presence: true
  validates :annict_id, uniqueness: { allow_nil: true }

  SEASON_NAME_LABELS = { "spring" => "春", "summer" => "夏", "autumn" => "秋", "winter" => "冬" }.freeze

  # 編集画面の年・季節セレクト用。season は "2025-spring" / "2025-"（年だけ）の形
  def season_year
    season.to_s.split("-", 2).first.presence
  end

  def season_name
    season.to_s.split("-", 2)[1].presence
  end

  def season_year=(value)
    assign_season(value.to_s.strip.presence, season_name)
  end

  def season_name=(value)
    assign_season(season_year, value.to_s.strip.presence)
  end

  # "2025-spring" => "2025年春", "2025-" => "2025年放送"
  def self.season_label(season)
    year, name = season.to_s.split("-")
    return season if year.blank?
    return "#{year}年放送" if name.blank?

    "#{year}年#{SEASON_NAME_LABELS.fetch(name, name)}"
  end

  scope :by_season, ->(season) { where(season:) }
  scope :search, ->(q) { where("title ILIKE :q OR title_en ILIKE :q", q: "%#{sanitize_sql_like(q)}%") }
  scope :by_popularity, -> { order(watchers_count: :desc) }

  COVER_IMAGE_RETRY_AFTER = 30.days

  scope :without_cover_image, -> { where(cover_image_url: [ nil, "" ]) }
  # 画像を取りに行く作品を、取りに行く順で。まだ試していない作品を人気順に並べ、その後ろに前回から間隔の空いた作品を並べる
  scope :cover_image_fetch_order, -> {
    without_cover_image
      .where(cover_image_attempted_at: [ nil, ..COVER_IMAGE_RETRY_AFTER.ago ])
      .order(Arel.sql("animes.cover_image_attempted_at IS NOT NULL"))
      .by_popularity
  }
  scope :by_year, ->(year) { where("animes.season LIKE ?", "#{year.to_i}-%") }
  scope :by_season_name, ->(name) { where("animes.season LIKE ?", "%-#{sanitize_sql_like(name.to_s)}") }

  # クロール依頼の有無・状態。シリーズ所属アニメはシリーズ単位で依頼するので、シリーズへの依頼も見る
  scope :with_crawl_status, ->(statuses) {
    requests = CrawlRequest.where(status: statuses)
    where(id: requests.where.not(anime_id: nil).select(:anime_id))
      .or(where(anime_series_id: requests.where.not(anime_series_id: nil).select(:anime_series_id)))
  }
  scope :without_crawl_request, -> {
    where.not(id: CrawlRequest.where.not(anime_id: nil).select(:anime_id))
      .where("animes.anime_series_id IS NULL OR animes.anime_series_id NOT IN (?)",
             CrawlRequest.where.not(anime_series_id: nil).select(:anime_series_id))
  }

  SEASON_NAMES_IN_ORDER = %w[winter spring summer autumn].freeze

  # today のシーズンまでの、直近 years 年分のシーズン（"2026-autumn" の形）。放送前のシーズンは含めない
  def self.seasons_until(today, years:)
    current_index = (today.month - 1) / 3 # 1〜3月が winter
    (today.year - years + 1..today.year).flat_map do |year|
      SEASON_NAMES_IN_ORDER.each_with_index.filter_map do |name, i|
        "#{year}-#{name}" if year < today.year || i <= current_index
      end
    end
  end

  # season の最初の日。年だけなら（series_sort_key と同じく）その年の最後の季節とみなす。未設定なら nil
  def self.season_start_date(season)
    year, name = season.to_s.split("-", 2)
    return if year.blank?

    Date.new(year.to_i, (SEASON_NAMES_IN_ORDER.index(name) || 3) * 3 + 1)
  end

  # 放送が始まってすぐは、資料に曲が載っていないことがある
  SONGS_SETTLE_PERIOD = 30.days

  # 曲を集められるようになる日時。来年の作品も先に登録されるので、登録日だけでは決められない
  def self.songs_available_at(created_at:, season:)
    started_on = season_start_date(season)
    [ created_at, (started_on.in_time_zone + SONGS_SETTLE_PERIOD if started_on) ].compact.max
  end

  # season の放送が today までに始まっているか。季節が無い（"2025-"）・未設定（nil）の作品は、年が今年以前なら始まっているとみなす。
  # season の文字列は季節の名前の辞書順になり時系列で比べられないので、SEASON_NAMES_IN_ORDER の位置で比べる
  def self.season_started?(season, today = Date.current)
    year, name = season.to_s.split("-", 2)
    return true if year.blank?

    year = year.to_i
    return year < today.year if year != today.year
    return true if name.blank?

    SEASON_NAMES_IN_ORDER.index(name).to_i <= (today.month - 1) / 3
  end

  # 放送が today までに始まっている作品。判定は season_started? に任せ、DB にある season のうち放送前のものを除く。
  # NOT IN だけだと season が nil の作品まで落ちるので、nil は明示的に残す
  scope :season_started, ->(today = Date.current) {
    upcoming = Anime.unscoped.distinct.pluck(:season).reject { |season| Anime.season_started?(season, today) }
    where(arel_table[:season].eq(nil).or(arel_table[:season].not_in(upcoming)))
  }

  # シリーズの中での並び順。series_order を優先し、無ければ放送時期の順、同じ時期なら id 順。
  # 年だけの作品はその年の最後、時期が未設定の作品は全体の最後に並ぶ。
  # 読み込み済みの作品を並べる場所があるので、SQL ではなく sort_by で使う
  def series_sort_key
    [ series_order || Float::INFINITY, *Anime.season_sort_key(season), id ]
  end

  # season を時系列に並べるためのキー。年だけならその年の最後、未設定なら全体の最後
  def self.season_sort_key(season)
    year, name = season.to_s.split("-", 2)
    [ year.presence&.to_i || Float::INFINITY, SEASON_NAMES_IN_ORDER.index(name) || Float::INFINITY ]
  end

  # 登録されている放送時期。新しい順
  def self.seasons_newest_first
    distinct.pluck(:season).compact_blank.sort_by { |season| season_sort_key(season) }.reverse
  end

  # 放送時期の新しい順。文字列のままだと同じ年が季節の名前の辞書順になる。年だけの作品はその年の先頭、未設定は最後
  scope :newest_season_first, -> {
    order(Arel.sql("NULLIF(split_part(animes.season, '-', 1), '') DESC NULLS LAST, " \
                   "array_position(ARRAY['#{SEASON_NAMES_IN_ORDER.join("','")}'], split_part(animes.season, '-', 2)) DESC NULLS FIRST"))
  }

  # 自身の楽曲、もしくは所属シリーズの共通楽曲があるアニメのみ
  scope :with_songs, -> {
    where(
      "EXISTS (
         SELECT 1 FROM anime_songs
         WHERE anime_songs.anime_id = animes.id
       ) OR (
         animes.anime_series_id IS NOT NULL AND EXISTS (
           SELECT 1 FROM series_songs
           WHERE series_songs.anime_series_id = animes.anime_series_id
         )
       )"
    )
  }

  private

    # 年が無ければ未設定、季節が無ければ "2025-"。季節は SEASON_NAMES_IN_ORDER のどれかだけ受け付ける
    def assign_season(year, name)
      name = nil unless SEASON_NAMES_IN_ORDER.include?(name)
      self.season = year.to_s.match?(/\A\d{4}\z/) ? "#{year}-#{name}" : nil
    end
end
