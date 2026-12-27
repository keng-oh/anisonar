class CrawlRequest < ApplicationRecord
  belongs_to :anime, optional: true
  belongs_to :anime_series, optional: true

  enum :status, { pending: "pending", crawling: "crawling", done: "done", failed: "failed" }

  # クロールが終わった状態。やり直しの対象になる
  FINISHED_STATUSES = %w[done failed].freeze

  validate :exactly_one_target

  # 作品名（アニメのタイトル、またはシリーズ名）に部分一致する依頼
  scope :search_target, ->(q) {
    pattern = "%#{sanitize_sql_like(q)}%"
    where(anime_id: Anime.where("title ILIKE :q OR title_en ILIKE :q", q: pattern).select(:id))
      .or(where(anime_series_id: AnimeSeries.where("name ILIKE :q", q: pattern).select(:id)))
  }

  # クロールが終わった依頼。依頼を更新するのは状態を変える処理だけなので、updated_at が最後にクロールした日時になる
  scope :finished, -> { where(status: FINISHED_STATUSES) }
  scope :crawled_before, ->(date) { finished.where(updated_at: ...date.in_time_zone) }

  # 対象の作品に、放送が始まっているものが1つ以上ある依頼
  scope :with_started_anime, -> {
    started = Anime.season_started
    where(anime_id: started.select(:id))
      .or(where(anime_series_id: started.where.not(anime_series_id: nil).select(:anime_series_id)))
  }

  # 視聴者数（シリーズは所属作品の最大値。#watchers_count と同じ）の多い順
  scope :by_popularity, -> {
    order(Arel.sql(<<~SQL.squish), :id)
      COALESCE((
        SELECT MAX(animes.watchers_count) FROM animes
        WHERE animes.id = crawl_requests.anime_id OR animes.anime_series_id = crawl_requests.anime_series_id
      ), 0) DESC
    SQL
  }

  # クロールキューの画面の絞り込み（まとめて再実行と共用する）。
  # 最後にクロールした日の指定は、処理待ち・クロール中では無視し、日付として読めなければ使わない
  def self.filter_by(status:, q: nil, crawled_before: nil)
    requests = all
    requests = requests.search_target(q) if q.present?
    requests = requests.where(status: status) if status != "all"
    date = parse_date(crawled_before)
    requests = requests.crawled_before(date) if date && includes_finished?(status)
    requests
  end

  # 画面の状態の絞り込みが、完了・失敗の依頼を含みうるか
  def self.includes_finished?(status) = status == "all" || FINISHED_STATUSES.include?(status)

  # 日付の入力欄が送る "2026-01-31" の形だけを受け付ける
  def self.parse_date(value)
    Date.iso8601(value.to_s) if value.to_s.match?(/\A\d{4}-\d{2}-\d{2}\z/)
  rescue Date::Error
    nil
  end
  private_class_method :parse_date

  def finished?
    FINISHED_STATUSES.include?(status)
  end

  def watchers_count
    target_animes.map(&:watchers_count).max || 0
  end

  # クロール対象のアニメ一覧。シリーズ依頼なら所属アニメ全て、単体依頼ならそのアニメのみ。
  # includes(anime_series: :animes) を活かすため DB ではなくメモリ上でソートする
  def target_animes
    return [ anime ] unless anime_series

    anime_series.animes.sort_by { |a| [ a.series_order || Float::INFINITY, a.season.to_s, a.id ] }
  end

  # スキーム・末尾スラッシュの違いで同じページが複数残ると、その分だけ
  # 探索サブワークフローと scrape が余計に走るため、取得時に寄せる。
  # アニメ側に登録されている値そのものは影響範囲が広いので変更しない。
  def target_urls
    UrlDeduplicator.call(target_animes.flat_map { |a| [ a.wikipedia_url, a.official_site_url ] })
  end

  def target_label
    anime_series ? "#{anime_series.name}（シリーズ）" : anime.title
  end

  private

    def exactly_one_target
      return if anime.present? ^ anime_series.present?

      errors.add(:base, "アニメかシリーズのどちらか一方を指定してください")
    end
end
