module Sitemap
  # sitemap に載せる URL の元になるデータ。ActiveRecord のオブジェクトは作らず [id, lastmod] だけを取る
  class Entries
    PER_PAGE = 10_000

    ANIME_LASTMOD_SQL = <<~SQL.squish
      GREATEST(animes.updated_at,
               (SELECT MAX(anime_songs.updated_at) FROM anime_songs WHERE anime_songs.anime_id = animes.id))
    SQL

    SERIES_LASTMOD_SQL = <<~SQL.squish
      GREATEST(anime_series.updated_at,
               (SELECT MAX(series_songs.updated_at) FROM series_songs WHERE series_songs.anime_series_id = anime_series.id),
               (SELECT MAX(anime_songs.updated_at) FROM anime_songs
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

    def self.content_updated_at
      [ AnimeSong.maximum(:updated_at), SeriesSong.maximum(:updated_at) ].compact.max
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
    private_class_method :animes_scope, :anime_series_scope, :paged
  end
end
