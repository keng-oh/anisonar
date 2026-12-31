module Admin
  class AnimesController < BaseController
    BULK_ENQUEUE_LIMIT = 50
    # アルバムの ID か、https://open.spotify.com/album/<ID>（/intl-ja/ やクエリが付いたものも）
    SPOTIFY_ALBUM = %r{\A(?:https://open\.spotify\.com/(?:intl-[a-z-]+/)?album/)?(?<id>[A-Za-z0-9]{22})/?(?:[?#]\S*)?\z}

    def index
      animes = sorted(filtered_animes.includes(:anime_series, :anime_songs))

      @pagy, @animes = pagy(:offset, animes, limit: 20)
      @crawl_statuses = crawl_statuses_for(@animes)
      @years = Anime.where.not(season: [ nil, "" ]).distinct.pluck(Arel.sql("split_part(season, '-', 1)")).compact_blank.sort.reverse
    end

    # チェックしたアニメ、または絞り込んだ結果（放送前を除き、上から最大 BULK_ENQUEUE_LIMIT 件）をクロールキューへ追加する
    def bulk_enqueue_crawl_requests
      animes =
        if params[:scope] == "filtered"
          filtered_animes.season_started
        elsif params[:anime_ids].present?
          Anime.where(id: params[:anime_ids])
        else
          return redirect_back_or_to(admin_animes_path, alert: "クロール依頼するアニメを選んでください")
        end
      animes = sorted(animes).limit(BULK_ENQUEUE_LIMIT * CrawlRequests::BulkEnqueueService::CANDIDATE_FACTOR)
      created = CrawlRequests::EnqueueService.call(animes: animes, limit: BULK_ENQUEUE_LIMIT)
      redirect_back_or_to admin_animes_path, notice: "#{created.size} 件をクロールキューに追加しました（依頼済みのものは除きました）"
    end

    def edit
      @anime = Anime.find(params[:id])
      prepare_album_import
    end

    def update
      @anime = Anime.find(params[:id])
      if @anime.update(anime_params)
        redirect_to return_to_list_path(admin_animes_path), notice: "更新しました"
      else
        prepare_album_import
        render :edit, status: :unprocessable_entity
      end
    end

    def enqueue_crawl_request
      anime = Anime.find(params[:id])
      # シリーズ所属アニメは別シーズンの情報混入を避けるため、シリーズ単位でまとめてクロールする
      # URL が無くても n8n がタイトルで Wikipedia を検索するので、URL の有無は問わない
      crawl_request = CrawlRequests::EnqueueService.call(animes: [ anime ]).first
      if crawl_request
        redirect_to edit_admin_anime_path(anime, return_to: params[:return_to].presence), notice: "「#{crawl_request.target_label}」をクロールキューへ追加しました"
      else
        redirect_to edit_admin_anime_path(anime, return_to: params[:return_to].presence), alert: "このアニメ（またはシリーズ）はすでにクロール依頼があります"
      end
    end

    def album_import
      anime = Anime.find(params[:id])
      input = params.expect(album_import: [ :spotify_album, :song_type, :target ])
      spotify_album_id = SPOTIFY_ALBUM.match(input[:spotify_album].to_s.strip)&.[](:id)

      if (error = album_import_error(anime, input, spotify_album_id))
        return redirect_to edit_admin_anime_path(anime, return_to: params[:return_to].presence, album_import: input), alert: error
      end

      AlbumImportJob.perform_later(spotify_album_id, anime.id, input[:target] == "series", input[:song_type], current_user.id)
      redirect_to edit_admin_anime_path(anime, return_to: params[:return_to].presence), notice: "取り込みを開始しました"
    end

    def bulk_cover_image_resolve
      limit = (params[:limit].presence || 20).to_i.clamp(1, 100)
      count = CoverImages::BulkEnqueuer.call(limit: limit)
      redirect_to cover_images_admin_integrations_path, notice: "#{count} 件の画像取得を開始しました"
    end

    private

      def anime_params
        params.expect(anime: [ :title, :title_en, :media_type, :status, :season_year, :season_name, :cover_image_url ])
      end

      def album_import_error(anime, input, spotify_album_id)
        return "Spotify のアルバムの URL か ID を入力してください" unless spotify_album_id
        return "種別を選んでください" unless AnimeSong.song_types.key?(input[:song_type])
        return "帰属先を選んでください" unless %w[anime series].include?(input[:target])

        "シリーズの無い作品なので、シリーズ共通では取り込めません" if input[:target] == "series" && anime.anime_series_id.nil?
      end

      # 「残りを取り込む」と、入力エラーの後は、フォームの値が params で渡る
      def prepare_album_import
        @registered_albums = Albums::RegisteredAlbums.call(anime: @anime)
        @album_import_values = params.permit(album_import: [ :spotify_album, :song_type, :target ])[:album_import] || {}
      end

      CRAWL_FILTERS = {
        "none"    => ->(animes) { animes.without_crawl_request },
        "waiting" => ->(animes) { animes.with_crawl_status(%w[pending crawling]) },
        "done"    => ->(animes) { animes.with_crawl_status("done") },
        "failed"  => ->(animes) { animes.with_crawl_status("failed") }
      }.freeze

      def filtered_animes
        animes = Anime.all
        animes = animes.search(params[:q])                     if params[:q].present?
        animes = animes.where(media_type: params[:media_type]) if params[:media_type].present?
        animes = animes.where(status: params[:status])         if params[:status].present?
        animes = animes.by_year(params[:year])                 if params[:year].present?
        animes = animes.by_season_name(params[:season_name])   if params[:season_name].present?
        animes = animes.with_songs                             if params[:songs] == "with"
        animes = animes.where.not(id: Anime.with_songs.select(:id)) if params[:songs] == "without"
        animes = CRAWL_FILTERS[params[:crawl]].call(animes)    if CRAWL_FILTERS.key?(params[:crawl])
        animes
      end

      # 一覧の各アニメのクロール依頼（アニメ自身か、所属シリーズへの依頼）
      def crawl_statuses_for(animes)
        series_ids = animes.filter_map(&:anime_series_id)
        requests = CrawlRequest.where(anime_id: animes.map(&:id)).or(CrawlRequest.where(anime_series_id: series_ids)).to_a
        by_anime = requests.select(&:anime_id).index_by(&:anime_id)
        by_series = requests.select(&:anime_series_id).index_by(&:anime_series_id)
        animes.to_h { |a| [ a.id, (by_series[a.anime_series_id] if a.anime_series_id) || by_anime[a.id] ] }
      end

      SORT_OPTIONS = {
        "popularity" => ->(animes) { animes.order(watchers_count: :desc).newest_season_first },
        "season"     => ->(animes) { animes.newest_season_first.order(title: :asc) },
        "title"      => ->(animes) { animes.order(title: :asc) }
      }.freeze

      def sorted(animes)
        SORT_OPTIONS.fetch(params[:sort], SORT_OPTIONS["popularity"]).call(animes)
      end
  end
end
