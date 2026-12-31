module Albums
  # Spotify のアルバムの全トラックを、指定した作品（またはそのシリーズ共通）の曲として取り込む。
  #
  # 既にある曲はそれを使い、曲名・アーティスト・紐付け・リンク・アルバムを上書きしない（どれを使うかは TrackAssigner が決める）。
  # 何度実行しても増えないので、途中で失敗したら最初からやり直してよい
  class ImportService
    Result = Data.define(:album, :created_count, :existing_count, :failures)
    Failure = Data.define(:title, :reason)

    # 曲を保存できなかった。そのトラックだけを巻き戻し、残りの取り込みは続ける
    class TrackError < StandardError; end

    # 取り込みを 1 本ずつにするための advisory lock のキー（値に意味は無い。ほかと重ならなければよい）
    LOCK_KEY = 25_001

    def self.call(...) = new(...).call

    # @param to_series [Boolean] 新しい曲を、作品ではなくシリーズ共通の曲にするか
    def initialize(spotify_album_id:, anime:, to_series:, song_type:, user:, client: Spotify::Client.new)
      raise ArgumentError, "シリーズの無い作品です" if to_series && anime.anime_series_id.nil?

      @spotify_album_id = spotify_album_id
      @anime            = anime
      @to_series        = to_series
      @song_type        = song_type
      @user             = user
      @client           = client
      @resolver         = ArtistResolver.new(anime:, user:)
    end

    # @return [Result]
    def call
      @album_data = @client.get_album(@spotify_album_id)
      tracks = fetch_tracks

      ApplicationRecord.transaction do
        # アーティストと連名はシリーズをまたぐので、アルバムやシリーズごとのロックでは重複を防げない
        ApplicationRecord.connection.execute("SELECT pg_advisory_xact_lock(#{LOCK_KEY})")
        @album = Album.find_or_create_by!(spotify_album_id: album_attributes[:spotify_album_id]) { |a| a.assign_attributes(album_attributes) }

        import(TrackAssigner.call(tracks:, anime: @anime, resolver: @resolver))
      end
    end

    private

      # Get Album に入っているトラックは最初の 1 ページだけなので、続きがあれば取る
      def fetch_tracks
        page = @album_data["tracks"]
        tracks = page["items"].dup
        while page["next"]
          page = @client.album_tracks(@spotify_album_id, offset: tracks.size)
          raise Spotify::Client::Error, "アルバムのトラックの続きが空" if page["items"].empty?

          tracks.concat(page["items"])
        end
        tracks
      end

      def album_attributes
        @album_attributes ||= {
          spotify_album_id: @album_data["id"],
          name:             @album_data["name"],
          image_url:        @album_data.dig("images", 0, "url"),
          release_date:     @album_data["release_date"]
        }
      end

      # 公開ページは登録順に並ぶので、収録順に保存する
      def import(assignments)
        failures = []
        saved = assignments.select do |assignment|
          ApplicationRecord.transaction(requires_new: true) { save(assignment) }
          log_existing(assignment) if assignment.song
          true
        rescue ActiveRecord::TransactionRollbackError
          # デッドロックなどでは外側のトランザクションも使えなくなるので、ジョブの再試行に任せる
          raise
        rescue TrackError, ArtistResolver::Unresolvable, ActiveRecord::ActiveRecordError => e
          failures << Failure.new(title: assignment.track["name"], reason: e.message)
          false
        end

        existing_count = saved.count(&:song)
        Result.new(album: @album, created_count: saved.size - existing_count, existing_count:, failures:)
      end

      def save(assignment)
        song = assignment.song
        if song.nil?
          song = create_song(assignment.track)
        elsif !assignment.same_series
          add_entry(song)
        elsif assignment.matched_by == :artist
          complete_artist(assignment.track["artists"])
        end
        link(song, assignment.track)
      end

      # 名前で見つけたアーティストに Spotify の ID を補い、未分解の連名なら確定する。
      # 前のトラックが同名の別人の ID を補っていると見つからなくなるが、曲はもう決まっているので新しくは作らない
      def complete_artist(track_artists)
        @resolver.resolve!(track_artists) if @resolver.find(track_artists)
      end

      def create_song(track)
        artist = @resolver.resolve!(track["artists"])
        save_song(Song.new(title: track["name"], created_by_user: @user), artist.id)
      end

      # 追加だけの保存では、保存済みの曲の updated_by_user は変わらない。人が紐付けを足した記録として入れておく
      def add_entry(song)
        song.updated_by_user = @user
        save_song(song, song.artist_id)
      end

      def save_song(song, artist_id)
        entry = { song_type: @song_type }
        Songs::SaveService.call(
          song:, artist_id:, user: @user, additive: true,
          anime_entries:  (@to_series ? nil : [ { anime_id: @anime.id, **entry } ]),
          series_entries: (@to_series ? [ { anime_series_id: @anime.anime_series_id, **entry } ] : nil)
        )
        raise TrackError, song.errors.full_messages.to_sentence unless song.persisted? && song.errors.none?

        song
      end

      # 取り込みの間に照合ジョブがリンクを付けていることがあるので、読み直してから確かめる
      def link(song, track)
        song.lock!
        if song.spotify_link.nil?
          Spotify::TrackLinker.call(song:, track_id: track["id"], album_attributes: (album_attributes if song.album_id.nil?))
        elsif song.album_id.nil?
          song.update_columns(album_id: @album.id)
        end
      end

      # 同じシリーズの同名の別の曲（1 期と 2 期の「メインテーマ」など）を使っても通知されないので、後から追えるように残す
      def log_existing(assignment)
        Rails.logger.info "[Albums::ImportService] album=#{@spotify_album_id} track=#{assignment.track['id']} " \
                          "title=#{assignment.track['name']} uses song_id=#{assignment.song.id} (#{assignment.matched_by})"
      end
  end
end
