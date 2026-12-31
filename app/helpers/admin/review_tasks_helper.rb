module Admin
  module ReviewTasksHelper
    # 見直しのタブごとの確認待ちの件数。メニュー・タブ・ダッシュボードで使う
    def review_pending_counts
      @review_pending_counts ||= { artist: ReviewTask.needs_review.count, attribution: AttributionDecision.awaiting_human.count }
    end

    def review_target_path(task)
      case task.target
      when Artist then edit_admin_artist_path(task.target)
      end
    end

    def review_task_state_label(task)
      return t("enums.review_task_result.#{task.result}") if task.result.present?

      t("enums.review_task_status.#{task.status}")
    end

    # 関係の相手の立場（n8n の role）の表示名
    def review_relation_role_label(role)
      { "voice_actor" => "声優", "character" => "演じるキャラクター", "member" => "メンバー", "unit" => "所属ユニット" }.fetch(role.to_s, role.to_s)
    end
  end
end
