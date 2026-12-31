module CrawlRequests
  # シリーズを再クロールした結果から、人や付け替え（Attributions）が直した紐づけを元に戻すものを取り除く。
  # 取り込みは無い紐づけを足すので、そのまま保存すると、直して外した紐づけがもう一度付く。
  class CorrectedLinkFilter
    def self.call(...) = new(...).call

    # @param songs_data [Array<Hash>] Songs::BulkSaveService に渡す形
    # @param anime_series [AnimeSeries, nil] nil（作品単体の依頼）なら何も取り除かない
    def initialize(songs_data:, anime_series:)
      @songs_data   = songs_data
      @anime_series = anime_series
    end

    def call
      return @songs_data unless @anime_series

      @songs_data.map do |data|
        song = Song.find_by(title: data[:title], artist_id: data[:artist_id])
        song ? filter(data, song) : data
      end
    end

    private

      def filter(data, song)
        if data[:series_entries] && song.anime_songs.exists?(anime_id: anime_ids)
          # 作品まで分かっている曲を、あいまいな紐づけに戻さない
          data.merge(series_entries: nil)
        elsif data[:anime_entries] && corrected?(song)
          # まだ曲の無い作品（新シーズン）は直した後に増えたものなので、紐づけてよい
          data.merge(anime_entries: data[:anime_entries].reject { |entry| covered_anime_ids.include?(entry[:anime_id]) })
        else
          data
        end
      end

      def corrected?(song)
        song.edited_by_human? || song.attribution_decisions.moved.exists?(anime_series_id: @anime_series.id)
      end

      def anime_ids = @anime_ids ||= @anime_series.animes.pluck(:id)

      def covered_anime_ids = @covered_anime_ids ||= AnimeSong.where(anime_id: anime_ids).distinct.pluck(:anime_id).to_set
  end
end
