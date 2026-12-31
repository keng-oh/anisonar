module Animes
  # 検索結果の 1 枚。series があればシリーズ、無ければ作品 1 件を表す
  WorkCard = Data.define(:anime, :series, :animes, :songs_count) do
    # works を 1 枚ずつのカードにする。group なら、作品が 2 件以上あるシリーズはシリーズのカードにする
    def self.build(works, group:)
      works = works.to_a
      series_ids = works.filter_map(&:anime_series_id)
      members = group ? Anime.where(anime_series_id: series_ids).includes(:anime_series).group_by(&:anime_series_id) : {}
      series_songs = SeriesSong.where(anime_series_id: series_ids).pluck(:anime_series_id, :song_id).group_by(&:first)
      anime_songs = AnimeSong.where(anime_id: works.map(&:id) | members.values.flatten.map(&:id)).pluck(:anime_id, :song_id).group_by(&:first)

      works.map do |work|
        siblings = members.fetch(work.anime_series_id, [])
        grouped = siblings.size > 1
        animes = grouped ? siblings : [ work ]
        # 同じ曲が複数の作品やシリーズに付いていても 1 曲と数える
        links = animes.flat_map { |anime| anime_songs.fetch(anime.id, []) } + series_songs.fetch(work.anime_series_id, [])
        new(anime: work, series: (siblings.first.anime_series if grouped), animes:, songs_count: links.map(&:last).uniq.size)
      end
    end

    def title = series ? series.name : anime.title

    def cover_image_url
      [ anime, *animes.sort_by(&:series_sort_key) ].filter_map { |a| a.cover_image_url.presence }.first
    end
  end
end
