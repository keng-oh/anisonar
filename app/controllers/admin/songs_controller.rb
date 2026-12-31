module Admin
  class SongsController < BaseController
    def all
      songs = Song.includes(:artist, :album, :platform_links, :platform_link_attempts, anime_songs: :anime, series_songs: :anime_series)
      songs = songs.search(params[:q]) if params[:q].present?
      songs = songs.by_song_type(params[:song_type]) if AnimeSong.song_types.key?(params[:song_type])
      songs = songs.by_anime_title(params[:anime_q]) if params[:anime_q].present?
      songs = PLATFORM_FILTERS.fetch(params[:platform], ->(s) { s }).call(songs)
      songs = sort_by_param(songs)

      @pagy, @songs = pagy(:offset, songs, limit: 20)
    end

    def new
      @song = Song.new
    end

    def create
      @song = Song.new(song_params)
      @song.created_by_user = current_user

      Songs::SaveService.call(**service_params)

      if @song.persisted?
        redirect_to all_admin_songs_path, notice: "「#{@song.title}」を登録しました"
      else
        render_failed_save :new
      end
    end

    def edit
      @song = Song.find(params[:id])
    end

    def update
      @song = Song.find(params[:id])
      @song.assign_attributes(song_params)

      Songs::SaveService.call(**service_params)

      if @song.errors.none?
        redirect_to return_to_song_list_path, notice: "「#{@song.title}」を更新しました"
      else
        render_failed_save :edit
      end
    end

    def destroy
      @song = Song.find(params[:id])
      title = @song.title
      @song.destroy!
      redirect_to return_to_song_list_path, notice: "「#{title}」を削除しました"
    end

    def spotify_link
      song = Song.find(params[:id])

      Spotify::TrackLinker.call(
        song:             song,
        track_id:         params[:platform_track_id],
        album_attributes: {
          spotify_album_id: params[:album_platform_id],
          name:             params[:album_name],
          image_url:        params[:album_image_url],
          release_date:     params[:album_release_date]
        }
      )

      backfill_artist_spotify_id(song.artist, params[:artist_spotify_id])
      redirect_to edit_admin_song_path(song, return_to: params[:return_to].presence), notice: "「#{song.title}」をSpotifyと連携しました"
    end

    helper_method :return_to_song_list_path

    private

      # 曲の編集は、楽曲一覧のほか、見直しの「曲の付け替え」からも開く
      def return_to_song_list_path
        return_to_list_path(all_admin_songs_path, admin_attribution_reviews_path)
      end

      SORT_OPTIONS = {
        "newest" => { created_at: :desc },
        "oldest" => { created_at: :asc },
        "title"  => { title: :asc }
      }.freeze

      # 「試したが見つからない」は手動で紐づけるべき曲、「未試行」は定期ジョブの順番待ち
      PLATFORM_FILTERS = {
        "unlinked"  => ->(songs) { songs.spotify_unlinked },
        "untried"   => ->(songs) { songs.spotify_untried },
        "not_found" => ->(songs) { songs.spotify_not_found }
      }.freeze

      def sort_by_param(songs)
        return songs.order_by_anime_popularity if params[:sort] == "anime_popularity"

        songs.order(SORT_OPTIONS.fetch(params[:sort], SORT_OPTIONS["newest"]))
      end

      def song_params
        params.expect(song: [ :title, :notes ])
      end

      def service_params
        {
          song:            @song,
          artist_id:       params.dig(:song, :artist_id),
          anime_entries:   entry_params(:anime_entries, :anime_id),
          series_entries:  entry_params(:series_entries, :anime_series_id),
          user:            current_user
        }
      end

      # フォームの添字付きの名前は { "0" => {...} } の形で届くので、配列に直す
      def entry_params(key, id_key)
        entries = params.dig(:song, key).presence&.values || []
        entries.map { |e| { id_key => e[id_key], song_type: e[:song_type] } }
      end

      # 紐づけの配列を置くのは保存に失敗したときだけ。フォームは nil なら DB の内容を表示する
      def render_failed_save(template)
        @anime_entries, @series_entries = service_params.values_at(:anime_entries, :series_entries)
        render template, status: :unprocessable_entity
      end

      # 選んだトラックのアーティスト情報で、まだ spotify_artist_id が無いアーティストにだけ補完する
      def backfill_artist_spotify_id(artist, spotify_artist_id)
        return if spotify_artist_id.blank? || artist.spotify_artist_id.present?

        artist.update!(spotify_artist_id: spotify_artist_id)
      rescue ActiveRecord::RecordInvalid => e
        Rails.logger.warn "[Admin::SongsController] failed to backfill spotify_artist_id=#{spotify_artist_id} artist_id=#{artist.id}: #{e.message}"
      end
  end
end
