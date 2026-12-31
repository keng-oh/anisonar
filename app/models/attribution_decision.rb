# 帰属の付け替えの、曲ごとの判断と結果。いつ・どの曲を・どこからどこへ移したかの履歴にもなる
class AttributionDecision < ApplicationRecord
  belongs_to :attribution_request
  belongs_to :song
  belongs_to :anime_series
  belongs_to :from_anime, class_name: "Anime", optional: true
  belongs_to :created_by_user, class_name: "User", optional: true

  enum :from_song_type, AnimeSong.song_types, prefix: :from
  enum :result, { pending: "pending", moved: "moved", kept: "kept", needs_review: "needs_review" }

  # LLM に 1 曲につき 1 回だけ聞くため、判断が付いた行がある曲は依頼に入れない
  scope :settled, -> { where(result: %w[moved kept needs_review]) }
  # 人の確認を待っている要確認。元の紐づけ（作品か、作品が無ければシリーズ）が無くなった曲は、直したとみなす
  scope :awaiting_human, -> {
    needs_review.where(<<~SQL.squish)
      CASE WHEN attribution_decisions.from_anime_id IS NULL THEN
        EXISTS (SELECT 1 FROM series_songs s
                WHERE s.song_id = attribution_decisions.song_id AND s.anime_series_id = attribution_decisions.anime_series_id)
      ELSE
        EXISTS (SELECT 1 FROM anime_songs a
                WHERE a.song_id = attribution_decisions.song_id AND a.anime_id = attribution_decisions.from_anime_id)
      END
    SQL
  }
end
