module Api
  module N8n
    # n8n の付け替え用ワークフローとの連携。依頼を取り、曲ごとの判断を返してもらう
    class AttributionRequestsController < BaseController
      def index
        status = params[:status].presence || "pending"
        limit = (params[:limit].presence || 1).to_i.clamp(1, 20)

        requests = AttributionRequest.where(status:).order(:created_at).limit(limit)
                                     .includes(anime_series: :animes, decisions: { song: :artist })

        render json: requests.map { |request| request_json(request) }
      end

      def update
        request = AttributionRequest.find(params[:id])
        if request.update(params.permit(:status, :error_message))
          Attributions::SummaryNotifier.call_if_finished(request.data_check_run) if request.failed?
          render json: { id: request.id, status: request.status }
        else
          render json: { errors: request.errors.full_messages }, status: :unprocessable_entity
        end
      rescue ArgumentError => e # enum に無い status
        render json: { errors: [ e.message ] }, status: :unprocessable_entity
      end

      # 曲ごとの判断を受け取って付け替える。外部 API を呼ばないので同期で処理する
      def decisions
        request = AttributionRequest.find(params[:id])
        items = params.permit(items: [ :decision_id, :verdict, :reason, :evidence, { entries: [ :anime_id, :song_type ] } ])
                      .fetch(:items, []).map(&:to_h)
        render json: Attributions::DecisionImporter.call(request, items)
      end

      private

        def request_json(request)
          series = request.anime_series
          {
            id: request.id,
            status: request.status,
            anime_series: { id: series.id, name: series.name },
            urls: UrlDeduplicator.call(series.animes.flat_map { |a| [ a.wikipedia_url, a.official_site_url ] }),
            animes: Attributions::TargetAnimes.call(series).map { |anime|
              { id: anime.id, title: anime.title, season: anime.season, season_label: Anime.season_label(anime.season),
                series_order: anime.series_order, media_type: anime.media_type }
            },
            songs: request.decisions.select(&:pending?).sort_by(&:id).map { |decision|
              { decision_id: decision.id, song_id: decision.song_id, title: decision.song.title, artist_name: decision.song.artist.name,
                current: { anime_id: decision.from_anime_id, song_type: decision.from_song_type } }
            }
          }
        end
    end
  end
end
