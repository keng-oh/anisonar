module CrawlRequests
  # クロール済みのシリーズのうち、前回のクロールの後で新しい作品の曲を集められるようになったものを、処理待ちに戻す。
  # 戻すと依頼の updated_at が新しくなるので、曲が見つからなくても同じ作品のために繰り返し戻すことはない。
  class NewSeasonRetryService
    # 放送が始まってすぐは、資料に曲が載っていないことがある
    SETTLE_PERIOD = 30.days

    def self.call(...) = new(...).call

    # @param limit [Integer] 戻す件数の上限。視聴者数の多い順に選ぶ
    def initialize(limit:, now: Time.current)
      @limit = limit
      @now   = now
    end

    # @return [Array<CrawlRequest>] 処理待ちに戻した依頼
    def call
      requests = CrawlRequest.where(id: request_ids).by_popularity.limit(@limit).includes(:anime, :anime_series)
      RetryService.call(requests:)
    end

    private

      def request_ids
        songless_animes.filter_map { |request_id, crawled_at, created_at, season|
          request_id if available_at(created_at, season).between?(crawled_at, @now)
        }.uniq
      end

      def songless_animes
        CrawlRequest.finished.joins(anime_series: :animes)
                    .where("NOT EXISTS (SELECT 1 FROM anime_songs WHERE anime_songs.anime_id = animes.id)")
                    .pluck("crawl_requests.id", "crawl_requests.updated_at", "animes.created_at", "animes.season")
      end

      # 曲を集められるようになった日時。来年の作品も先に登録されるので、登録日だけでは決められない
      def available_at(created_at, season)
        started_on = Anime.season_start_date(season)
        [ created_at, (started_on.in_time_zone + SETTLE_PERIOD if started_on) ].compact.max
      end
  end
end
