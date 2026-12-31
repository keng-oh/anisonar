module Albums
  # アルバムの各トラックに、既にある曲のどれを使うかを決める。決めるだけで、何も書き込まない。
  #
  # 「同じシリーズの曲」は、作品のシリーズの全作品の曲とシリーズ共通の曲（シリーズが無ければその作品の曲）。
  # 曲名とアーティストで探すのはこの中だけ。別の作品の同名の曲は、別の曲とみなす
  class TrackAssigner
    # song: 使う曲（新しく作るなら nil）、matched_by: :track_id / :artist / :voice、same_series: 同じシリーズの曲か
    Assignment = Data.define(:track, :song, :matched_by, :same_series)

    def self.call(...) = new(...).call

    def initialize(tracks:, anime:, resolver:)
      @tracks   = tracks
      @anime    = anime
      @resolver = resolver
      @assignments   = {}.compare_by_identity
      @found_artists = {}.compare_by_identity
      @used_song_ids = Set.new
    end

    # 段ごとに全トラックを見る。1 トラックずつ全部の段を試すと、LiSA 名義のトラックが先に並んでいるときに、
    # 「ユイ（LiSA）」の曲を、名義まで一致する後のトラックより先に取ってしまう
    # @return [Array<Assignment>] tracks と同じ並び
    def call
      assign(:track_id) { |track| song_linked_to(track) }
      assign(:artist)   { |track| songs_titled(track).find { |song| song.artist_id == found_artist(track)&.id } }
      assign(:voice)    { |track| songs_titled(track).find { |song| same_singer?(song, track) } }

      @tracks.map { |track| @assignments[track] || Assignment.new(track:, song: nil, matched_by: nil, same_series: false) }
    end

    private

      # 1 曲は 1 トラックにしか使わない（同名のトラックを別々の曲にするため）
      def assign(matched_by)
        @tracks.each do |track|
          next if @assignments.key?(track)

          song = yield(track)
          next unless song

          @used_song_ids << song.id
          @assignments[track] = Assignment.new(track:, song:, matched_by:, same_series: same_series?(song))
        end
      end

      # 同じトラックに複数の曲が紐づいていることがあるので、近いものから 1 曲に決める
      def song_linked_to(track)
        songs = songs_by_track_id.fetch(track["id"], []).reject { |song| used?(song) }
        songs.min_by { |song| [ same_series?(song) ? 0 : 1, title_key(song.title) == title_key(track["name"]) ? 0 : 1, song.id ] }
      end

      def songs_by_track_id
        @songs_by_track_id ||= PlatformLink.spotify.where(platform_track_id: @tracks.pluck("id")).includes(song: :platform_links)
                                           .group_by(&:platform_track_id).transform_values { |links| links.map(&:song) }
      end

      # TV サイズと通常版が混ざるので、包含（ArtistMatcher.same_title?）ではなく完全一致で比べる
      def songs_titled(track)
        series_songs_by_title.fetch(title_key(track["name"]), []).reject { |song| used?(song) }
      end

      def series_songs_by_title
        @series_songs_by_title ||= series_songs.group_by { |song| title_key(song.title) }
      end

      def series_songs
        @series_songs ||= begin
          series_id = @anime.anime_series_id
          anime_ids = series_id ? Anime.where(anime_series_id: series_id).select(:id) : @anime.id
          songs = Song.where(id: AnimeSong.where(anime_id: anime_ids).select(:song_id))
          songs = songs.or(Song.where(id: SeriesSong.where(anime_series_id: series_id).select(:song_id))) if series_id
          songs.includes(:platform_links, artist: :voice_actors).order(:id).to_a
        end
      end

      def same_series?(song)
        @series_song_ids ||= series_songs.to_set(&:id)
        @series_song_ids.include?(song.id)
      end

      def used?(song) = @used_song_ids.include?(song.id)

      def title_key(title) = NameNormalizer.call(title)

      def found_artist(track)
        @found_artists.fetch(track) { @found_artists[track] = @resolver.find(track["artists"]) }
      end

      def same_singer?(song, track)
        track["artists"].one? &&
          VoiceCreditMatcher.call(artist: song.artist, track_artist: track["artists"].first, found_artist: found_artist(track))
      end
  end
end
