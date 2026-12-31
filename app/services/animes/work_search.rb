module Animes
  # 作品の検索。同じシリーズの作品は 1 件にまとめる。
  #
  # 放送時期で絞ったときは、その時期の曲をすぐ見られるよう、まとめずに作品のまま返す。
  # 曲をたどれない作品（自身にもシリーズにも曲が無い）は出さない
  class WorkSearch
    def initialize(q: nil, season: nil)
      @q = q.presence
      @season = season.presence
    end

    # 結果 1 件につき 1 作品のリレーション。シリーズは、条件に合う中でいちばん人気の作品が代表になる
    def relation
      works = @season ? matches(Anime.with_songs).by_season(@season) : one_per_series(matches(with_songs_in_series))
      works.order(watchers_count: :desc, id: :asc)
    end

    # @return [Array<WorkCard>] works（1 ページ分の代表）と同じ順
    def cards(works)
      WorkCard.build(works, group: @season.nil?)
    end

    private

      def matches(animes)
        return animes unless @q

        # カードにはシリーズの名前を出すので、その名前でも見つかるようにする
        animes.merge(Anime.search(@q).or(Anime.where(anime_series_id: AnimeSeries.search(@q).select(:id))))
      end

      # 曲の無い期の名前で検索しても、曲のあるシリーズは見つかるようにする
      def with_songs_in_series
        with_songs = Anime.with_songs
        Anime.where(id: with_songs.select(:id)).or(Anime.where(anime_series_id: with_songs.where.not(anime_series_id: nil).select(:anime_series_id)))
      end

      def one_per_series(animes)
        # シリーズの無い作品は、シリーズの id と重ならない負の数で 1 件ずつの組にする
        group = "COALESCE(animes.anime_series_id, -animes.id)"
        Anime.where(id: animes.select("DISTINCT ON (#{group}) animes.id").order(Arel.sql("#{group}, animes.watchers_count DESC, animes.id")))
      end
  end
end
