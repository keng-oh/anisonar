module Attributions
  # 点検の「帰属の誤りの疑い」の候補から、シリーズごとに付け替えの依頼と曲ごとの判断の行を作る。
  # LLM には 1 曲につき 1 回だけ聞くので、判断が付いた曲と、前回の依頼がまだ終わっていない曲は入れない
  class EnqueueService
    HUMAN_EDITED_REASON = "人が編集した曲のため自動では付け替えない".freeze

    Item = Data.define(:song, :anime_series_id, :from_anime_id, :from_song_type)

    def self.call(run) = new(run).call

    def initialize(run)
      @run = run
    end

    # 作った依頼の数を返す
    def call
      result = @run.results.find_by(check_key: DataChecks::SeriesAttribution::KEY)
      return 0 if result.nil? || result.failed?

      items = load_items(result).reject { |item| skip?(item) }
      return 0 if items.empty?

      created = items.group_by(&:anime_series_id).sum { |series_id, series_items| create_requests(series_id, series_items) }
      SummaryNotifier.call_if_finished(@run) if created.positive?
      created
    end

    private

      def load_items(result)
        findings = result.findings
        series_ids = findings.where(record_type: "SeriesSong").pluck(:record_id)
        anime_ids = findings.where(record_type: "AnimeSong").pluck(:record_id)

        from_series = SeriesSong.where(id: series_ids).includes(song: :updated_by_user).map do |link|
          Item.new(song: link.song, anime_series_id: link.anime_series_id, from_anime_id: nil, from_song_type: link.song_type)
        end
        from_animes = AnimeSong.where(id: anime_ids).includes(:anime, song: :updated_by_user).filter_map do |link|
          next unless link.anime.anime_series_id

          Item.new(song: link.song, anime_series_id: link.anime.anime_series_id, from_anime_id: link.anime_id, from_song_type: link.song_type)
        end
        (from_series + from_animes).uniq { |item| [ item.song.id, item.anime_series_id, item.from_anime_id ] }
      end

      def skip?(item)
        @excluded ||= begin
          settled = AttributionDecision.settled.pluck(:song_id, :anime_series_id)
          in_flight = AttributionDecision.pending.joins(:attribution_request).merge(AttributionRequest.unfinished)
                                         .pluck(:song_id, :anime_series_id)
          (settled + in_flight).to_set
        end
        @excluded.include?([ item.song.id, item.anime_series_id ])
      end

      def create_requests(series_id, items)
        human, ai = items.partition { |item| edited_by_human?(item.song) }
        count = 0
        ActiveRecord::Base.transaction do
          if human.any?
            create_request(series_id, human, status: :done, result: :needs_review, reason: HUMAN_EDITED_REASON)
            count += 1
          end
          if ai.any?
            create_request(series_id, ai, status: :pending, result: :pending)
            count += 1
          end
        end
        count
      end

      def create_request(series_id, items, status:, result:, reason: nil)
        request = AttributionRequest.create!(data_check_run: @run, anime_series_id: series_id, status:)
        items.each do |item|
          request.decisions.create!(
            song: item.song, anime_series_id: series_id, from_anime_id: item.from_anime_id, from_song_type: item.from_song_type,
            result:, reason:, decided_at: (Time.current if result == :needs_review), created_by_user: (bot if result == :needs_review)
          )
        end
      end

      def edited_by_human?(song)
        song.updated_by_user.present? && !song.updated_by_user.ai?
      end

      def bot = @bot ||= User.ai_bot
  end
end
