module Albums
  # 作品の曲かシリーズ共通の曲が入っているアルバム。曲数の多い順。
  # 残りの曲を同じ場所に取り込めるよう、既にある曲に合わせた帰属先と種別の初期値を付ける
  class RegisteredAlbums
    # target: "anime" / "series"
    Entry = Data.define(:album, :songs_count, :target, :song_type)
    Link = Data.define(:album_id, :song_id, :song_type, :target)

    def self.call(...) = new(...).call

    def initialize(anime:)
      @anime = anime
    end

    # @return [Array<Entry>]
    def call
      links = links_of(AnimeSong.where(anime_id: @anime.id), "anime")
      links += links_of(SeriesSong.where(anime_series_id: @anime.anime_series_id), "series") if @anime.anime_series_id
      links_by_album = links.group_by(&:album_id)

      Album.where(id: links_by_album.keys).map { |album| entry(album, links_by_album[album.id]) }
           .sort_by { |entry| [ -entry.songs_count, entry.album.name ] }
    end

    private

      def links_of(relation, target)
        relation.joins(:song).where.not(songs: { album_id: nil }).pluck("songs.album_id", :song_id, :song_type)
                .map { |album_id, song_id, song_type| Link.new(album_id:, song_id:, song_type:, target:) }
      end

      def entry(album, links)
        Entry.new(
          album:,
          songs_count: links.uniq(&:song_id).size,
          target:      most_common(links.map(&:target), %w[anime series]),
          song_type:   default_song_type(links)
        )
      end

      # 主題歌が入っているアルバムの残りは、主題歌ではない
      def default_song_type(links)
        song_type = most_common(links.map(&:song_type), AnimeSong.song_types.keys)
        %w[op ed].include?(song_type) ? "other" : song_type
      end

      # 同数なら order で先のもの
      def most_common(values, order)
        counts = values.tally
        order.max_by { |value| [ counts.fetch(value, 0), -order.index(value) ] }
      end
  end
end
