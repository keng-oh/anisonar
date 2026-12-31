module Animes
  # シリーズのページに出す内容。作品ごとに OP・ED だけを並べ、ほかの種別は曲数だけを出す
  class SeriesOverview
    Section = Data.define(:anime, :links, :rest_count)

    MAIN_TYPES = %w[op ed].freeze

    # sections は曲のある作品、songless は曲の無い作品。どちらもシリーズの中の並び順
    Result = Data.define(:animes, :sections, :songless, :shared, :songs_count)

    def self.call(...) = new(...).call

    def initialize(series:)
      @series = series
    end

    def call
      animes = @series.animes.sort_by(&:series_sort_key)
      types = AnimeSong.where(anime_id: animes.map(&:id)).pluck(:anime_id, :song_type, :song_id).group_by(&:first)
      main = AnimeSong.where(anime_id: animes.map(&:id), song_type: MAIN_TYPES)
        .includes(song: SongSections::SONG_ASSOCIATIONS).order(:song_type, :id).group_by(&:anime_id)
      shared = @series.series_songs.includes(song: SongSections::SONG_ASSOCIATIONS).order(:song_type, :id).to_a

      with_songs, songless = animes.partition { |anime| types.key?(anime.id) }
      sections = with_songs.map do |anime|
        links = main.fetch(anime.id, [])
        Section.new(anime:, links:, rest_count: types[anime.id].size - links.size)
      end
      # 同じ曲が複数の作品やシリーズに付いていても 1 曲と数える
      songs_count = (types.values.flatten(1).map(&:last) | shared.map(&:song_id)).size

      Result.new(animes:, sections:, songless:, shared:, songs_count:)
    end
  end
end
