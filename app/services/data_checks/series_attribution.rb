module DataChecks
  # シーズンごとの作品に紐づけるべき曲が、シリーズや 1 つの作品にまとめて紐づいている疑いを拾う。
  # シリーズは 1 回だけクロールされ、その後に Annict 同期で増えた作品には曲が無いのが普通なので、
  # 最後に完了したクロールより後に作られた作品と放送前の作品は数えない（数えると「未収集」が候補に混ざる）
  class SeriesAttribution
    KEY = "series_attribution"
    LABEL = "帰属の誤りの疑い"
    DESCRIPTION = "放送済みの作品が 2 つ以上あるシリーズで、曲がシリーズに直接紐づいているか、1 つの作品にだけ紐づいている。付け替えで要確認になった曲も、直すか「今のままでよい」にするまで残る"

    REASON_SERIES = "シリーズに直接紐づいている"
    REASON_SKEWED = "1 作品に偏っている"
    REASON_NEEDS_REVIEW = "付け替え先を判断できなかった"

    def self.call(today: Date.current) = new(today:).call

    def initialize(today:)
      @today = today
    end

    def call
      crawled_at = CrawlRequest.done.where.not(anime_series_id: nil).group(:anime_series_id).maximum(:updated_at)
      return [] if crawled_at.empty?

      animes_by_series = Anime.where(anime_series_id: crawled_at.keys)
                              .includes(anime_songs: { song: :artist })
                              .group_by(&:anime_series_id)
      series_by_id = AnimeSeries.where(id: crawled_at.keys).includes(series_songs: { song: :artist }).index_by(&:id)
      # LLM が付け替えた曲・今のままと判断した曲は、聞き直さないので候補から外す（要確認の曲は人が直すまで残す）
      @settled = AttributionDecision.where(result: %w[moved kept]).pluck(:anime_series_id, :song_id).to_set
      @needs_review = AttributionDecision.where(result: "needs_review").pluck(:anime_series_id, :song_id, :from_anime_id).to_set

      @registered_by_admin = Song.registered_by_admin.ids.to_set

      crawled_at.keys.sort.flat_map do |series_id|
        series = series_by_id[series_id]
        animes = animes_by_series.fetch(series_id, [])
        next [] unless series

        findings_for(series, animes, crawled_at[series_id])
      end
    end

    private

      def findings_for(series, animes, crawled_at)
        counted = animes.select { |anime| Anime.season_started?(anime.season, @today) && anime.created_at <= crawled_at }
        return [] if counted.size < 2

        siblings = siblings_text(animes)
        findings = series.series_songs.sort_by(&:id).reject { |link| skip?(series, link) }.map do |link|
          build(link, REASON_SERIES, "シリーズ「#{series.name}」", siblings)
        end

        with_songs = counted.select { |anime| anime.anime_songs.any? }
        if with_songs.size == 1
          anime = with_songs.first
          findings += anime.anime_songs.sort_by(&:id).reject { |link| skip?(series, link) }
                           .map { |link| build(link, REASON_SKEWED, anime.title, siblings) }
        else
          # 1 曲でも付け替わると偏りが無くなり、同じ作品に残った要確認の曲が一覧から消えてしまうので、ここで拾う
          findings += animes.sort_by(&:series_sort_key).flat_map do |anime|
            anime.anime_songs.sort_by(&:id).select { |link| needs_review?(series, anime, link) }
                 .map { |link| build(link, REASON_NEEDS_REVIEW, anime.title, siblings) }
          end
        end
        findings
      end

      def skip?(series, link) = @registered_by_admin.include?(link.song_id) || @settled.include?([ series.id, link.song_id ])

      def needs_review?(series, anime, link)
        @needs_review.include?([ series.id, link.song_id, anime.id ]) && @registered_by_admin.exclude?(link.song_id)
      end

      def build(link, reason, target, siblings)
        song = link.song
        Finding.new(
          record: link,
          label: "#{song.title} / #{song.artist.name}",
          detail: "#{reason}\n今の紐づけ先: #{target}（#{I18n.t("enums.song_type.#{link.song_type}")}）\n同じシリーズの作品: #{siblings}"
        )
      end

      # 人が判断するときに放送前・新シーズンも見えるよう、数えない作品も含めてシリーズの全作品を並べる
      def siblings_text(animes)
        animes.sort_by(&:series_sort_key)
              .map { |anime| "#{anime.title}（#{Anime.season_label(anime.season) || '時期不明'}）#{anime.anime_songs.size}曲" }
              .join("、")
      end
  end
end
