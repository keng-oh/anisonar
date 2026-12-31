module Animes
  # アニメのページに出す曲を、種別ごとにまとめる。
  #
  # 所属シリーズの共通の曲も、同じ種別の中で作品の曲の後ろに並べる。作品にも付いている曲は作品の曲としてだけ出す。
  # 種別は enum の定義順、その中は登録順
  class SongSections
    Section = Data.define(:song_type, :rows)
    Row = Data.define(:song, :shared)

    SONG_ASSOCIATIONS = [ :artist, :album, :platform_links ].freeze

    def self.call(...) = new(...).call

    def initialize(anime:)
      @anime = anime
    end

    # @return [Array<Section>] 曲の無い種別は含まない
    def call
      own = @anime.anime_songs.includes(song: SONG_ASSOCIATIONS).order(:id).to_a
      shared = shared_songs.where.not(song_id: own.map(&:song_id)).includes(song: SONG_ASSOCIATIONS).order(:id).uniq(&:song_id)

      AnimeSong.song_types.keys.filter_map do |song_type|
        rows = [ [ own, false ], [ shared, true ] ].flat_map do |links, is_shared|
          links.select { |link| link.song_type == song_type }.map { |link| Row.new(song: link.song, shared: is_shared) }
        end
        Section.new(song_type:, rows:) if rows.any?
      end
    end

    private

      def shared_songs
        @anime.anime_series_id ? SeriesSong.where(anime_series_id: @anime.anime_series_id) : SeriesSong.none
      end
  end
end
