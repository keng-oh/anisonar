module Admin
  # 帰属の付け替えの履歴
  class AttributionDecisionsController < BaseController
    def index
      @result = AttributionDecision.results.key?(params[:result].to_s) ? params[:result] : nil
      decisions = AttributionDecision.includes(:anime_series, :from_anime, song: :artist)
                                     .order(Arel.sql("decided_at DESC NULLS LAST"), id: :desc)
      decisions = @result ? decisions.where(result: @result) : decisions.where.not(result: "pending")
      @pagy, @decisions = pagy(:offset, decisions, limit: 50)
      @to_animes = Anime.where(id: @decisions.flat_map { |d| d.to_entries.map { |e| e["anime_id"] } }).index_by(&:id)
    end
  end
end
