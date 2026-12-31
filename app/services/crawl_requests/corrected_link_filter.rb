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
        corrected_at = corrected_at(song)
        if data[:series_entries]
          # 作品まで分かっている曲も、あいまいな紐づけに戻さない
          corrected_at || song.anime_songs.exists?(anime_id: animes.keys) ? data.merge(series_entries: nil) : data
        elsif data[:anime_entries] && corrected_at
          data.merge(anime_entries: data[:anime_entries].select { |entry| available_after?(entry[:anime_id], corrected_at) })
        else
          data
        end
      end

      # 人か付け替えが、この曲の紐づけを直した（今のままでよいと確かめた）日時。
      # 人の編集は、ほかの更新でも日時が進むが、紐づけを足さない側にずれるだけなので updated_at で足りる
      def corrected_at(song)
        decided_at = song.attribution_decisions.where(anime_series_id: @anime_series.id, result: %w[moved kept]).maximum(:updated_at)
        [ decided_at, (song.updated_at if song.edited_by_human?) ].compact.max
      end

      # 直した時点でまだ曲を集められなかった作品（新シーズン）には、紐づけてよい。
      # 曲が 1 つも無いことでは見分けない（直した結果、曲が無くなった作品もあるため）
      def available_after?(anime_id, corrected_at)
        anime = animes.fetch(anime_id)
        Anime.songs_available_at(created_at: anime.created_at, season: anime.season) > corrected_at
      end

      def animes = @animes ||= @anime_series.animes.index_by(&:id)
  end
end
