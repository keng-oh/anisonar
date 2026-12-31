# 最後に見た検索結果の条件を覚えておき、作品・シリーズのページからその結果へ戻れるようにする
module WorksSearchMemory
  extend ActiveSupport::Concern

  # セッションは Cookie に入る（上限 4KB）ので、長い検索語は切り詰める
  MAX_LENGTH = 100

  included do
    helper_method :works_search_conditions
  end

  private

    def remember_works_search
      # Turbo はリンクに触れただけで先読みする。開いていないページの条件で上書きしない
      return if request.headers["X-Sec-Purpose"] == "prefetch"

      session[:works_search] = params.permit(:q, :season, :page).to_h.compact_blank.transform_values { |value| value.first(MAX_LENGTH) }.presence
    end

    def works_search_conditions = session[:works_search] || {}
end
