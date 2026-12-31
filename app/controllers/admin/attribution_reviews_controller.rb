module Admin
  # 見直しの「曲の付け替え」。自動で付け替えられなかった曲を、人が直すか今のままにする
  class AttributionReviewsController < BaseController
    def index
      decisions = AttributionDecision.awaiting_human.includes(:anime_series, :from_anime, song: :artist)
                                     .order(decided_at: :desc, id: :desc)
      @pagy, @decisions = pagy(:offset, decisions, limit: 50)
    end

    # 判断済み（今のまま）にすると、点検の候補にも自動の付け替えにも戻らない
    def keep
      decision = AttributionDecision.needs_review.find_by(id: params[:id])
      return redirect_to(admin_attribution_reviews_path, alert: "要確認の曲ではありません") unless decision

      # 判断は曲ごと。同じシリーズの別の紐づけの要確認が残ると、同じ曲を何度も確認することになる
      AttributionDecision.needs_review.where(song_id: decision.song_id, anime_series_id: decision.anime_series_id)
                         .update_all(result: "kept", decided_at: Time.current, created_by_user_id: current_user.id, updated_at: Time.current)
      redirect_to admin_attribution_reviews_path, notice: "「#{decision.song.title}」を今のままにしました"
    end
  end
end
