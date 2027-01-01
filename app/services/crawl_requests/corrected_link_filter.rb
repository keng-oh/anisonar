module CrawlRequests
  # シリーズを再クロールした結果から、人や付け替え（Attributions）が直した紐づけを元に戻すものを取り除く。
  # 取り込みは無い紐づけを足すので、そのまま保存すると、直して外した紐づけがもう一度付く。
  #
  # 直した曲には、新シーズンへの紐づけも足さない。直して外したものか新しく見つかったものかを、
  # 日時や曲の有無からは確実に見分けられないため（続編でも使われた曲は、人が管理画面で足す）
  class CorrectedLinkFilter
    def self.call(...) = new(...).call

    # @param songs_data [Array<Hash>] Songs::BulkSaveService に渡す形
    # @param anime_series [AnimeSeries, nil] nil（作品単体の依頼）なら何も取り除かない
    def initialize(songs_data:, anime_series:)
      @songs_data   = songs_data
      @anime_series = anime_series
    end

    def call
      # 紐づけの無いシリーズは初めてのクロールで、戻して困るものが無い
      return @songs_data unless @anime_series && linked_series?

      @songs_data.map do |data|
        song = Song.find_by(title: data[:title], artist_id: data[:artist_id])
        song ? filter(data, song) : data
      end
    end

    private

      def filter(data, song)
        return data.merge(anime_entries: nil, series_entries: nil) if corrected?(song)
        # 作品まで分かっている曲を、あいまいな紐づけに戻さない
        return data.merge(series_entries: nil) if song.anime_songs.exists?(anime_id: anime_ids)

        data
      end

      def corrected?(song)
        song.edited_by_human? ||
          song.attribution_decisions.where(result: %w[moved kept]).exists?(anime_series_id: @anime_series.id)
      end

      def linked_series?
        AnimeSong.exists?(anime_id: anime_ids) || SeriesSong.exists?(anime_series_id: @anime_series.id)
      end

      def anime_ids = @anime_ids ||= @anime_series.animes.pluck(:id)
  end
end
