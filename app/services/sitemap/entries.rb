module Sitemap
  # sitemap に載せる URL の元になるデータ。ActiveRecord のオブジェクトは作らず [id, lastmod] だけを取る
  class Entries
    PER_PAGE = 10_000

    # 紐づけの表（anime_songs / series_songs）から、曲の行に出るものがすべてそろう結合と、その更新日時の最大値
    def self.song_joins(links) = <<~SQL.squish
      INNER JOIN songs ON songs.id = #{links}.song_id
      INNER JOIN artists ON artists.id = songs.artist_id
      LEFT JOIN albums ON albums.id = songs.album_id
      LEFT JOIN platform_links ON platform_links.song_id = songs.id
    SQL

    def self.song_lastmod(links) = <<~SQL.squish
      MAX(GREATEST(#{links}.updated_at, songs.updated_at, artists.updated_at, albums.updated_at, platform_links.updated_at))
    SQL

    ANIME_LASTMOD_SQL = <<~SQL.squish
      GREATEST(animes.updated_at,
               (SELECT #{song_lastmod("anime_songs")} FROM anime_songs #{song_joins("anime_songs")}
                  WHERE anime_songs.anime_id = animes.id))
    SQL

    SERIES_LASTMOD_SQL = <<~SQL.squish
      GREATEST(anime_series.updated_at,
               (SELECT #{song_lastmod("series_songs")} FROM series_songs #{song_joins("series_songs")}
                  WHERE series_songs.anime_series_id = anime_series.id),
               (SELECT #{song_lastmod("anime_songs")} FROM anime_songs #{song_joins("anime_songs")}
                  INNER JOIN animes ON animes.id = anime_songs.anime_id
                  WHERE animes.anime_series_id = anime_series.id))
    SQL

    # 年の一覧は新しい順。最新の年は / で載せるので除く
    def self.shelf_years = Songs::ShelfQuery.years.drop(1)

    def self.page_count(kind)
      case kind.to_s
      when "pages" then 1
      when "animes" then (animes_scope.count / PER_PAGE.to_f).ceil
      when "anime_series" then (anime_series_scope.count / PER_PAGE.to_f).ceil
      else 0
      end
    end

    def self.animes(page:)
      paged(animes_scope, ANIME_LASTMOD_SQL, page)
    end

    def self.anime_series(page:)
      paged(anime_series_scope, SERIES_LASTMOD_SQL, page)
    end

    # 子 sitemap 1 つの中の lastmod の最大値
    def self.lastmod(kind, page:)
      case kind.to_s
      when "animes" then animes(page:).map(&:last).max
      when "anime_series" then anime_series(page:).map(&:last).max
      else content_updated_at
      end
    end

    # 作品に紐づいた曲の、最後の更新
    def self.content_updated_at
      [ AnimeSong, SeriesSong ].filter_map { |links|
        links.joins(song_joins(links.table_name)).pick(Arel.sql(song_lastmod(links.table_name)))
      }.max
    end

    # 詳細ページに曲が出る作品だけ（アニメ詳細は anime_songs だけを出す）
    def self.animes_scope
      Anime.where("EXISTS (SELECT 1 FROM anime_songs WHERE anime_songs.anime_id = animes.id)")
    end

    def self.anime_series_scope
      AnimeSeries.where(<<~SQL.squish)
        EXISTS (SELECT 1 FROM series_songs WHERE series_songs.anime_series_id = anime_series.id)
        OR EXISTS (SELECT 1 FROM animes INNER JOIN anime_songs ON anime_songs.anime_id = animes.id
                   WHERE animes.anime_series_id = anime_series.id)
      SQL
    end

    def self.paged(scope, lastmod_sql, page)
      scope.order(:id).offset((page - 1) * PER_PAGE).limit(PER_PAGE)
        .pluck(:id, Arel.sql(lastmod_sql))
    end
    private_class_method :animes_scope, :anime_series_scope, :paged, :song_joins, :song_lastmod
  end
end
