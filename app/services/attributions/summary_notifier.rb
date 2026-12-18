module Attributions
  # 1 回の点検で作った付け替えの依頼がすべて終わったら、結果の件数を 1 回だけ通知する
  class SummaryNotifier
    TITLE = "Anisonar 帰属の付け替え"

    def self.call_if_finished(run, ntfy: Notifications::Channels::Ntfy.new, discord: Notifications::Channels::Discord.new)
      return if run.nil?

      requests = run.attribution_requests
      return if !requests.exists? || requests.unfinished.exists?
      # 同時に終わった依頼から二重に送らないよう、印を付けられた 1 回だけ送る
      return unless DataCheckRun.where(id: run.id, attribution_notified_at: nil).update_all(attribution_notified_at: Time.current) == 1

      body = message(run, requests)
      ntfy.notify(body, title: TITLE, priority: "default")
      discord.notify(body, title: TITLE)
    end

    def self.message(run, requests)
      counts = AttributionDecision.where(attribution_request: requests).group(:result).count
      url = Rails.application.routes.url_helpers.admin_attribution_decisions_url(**Rails.application.config.action_mailer.default_url_options)
      [
        "帰属の付け替え（#{run.started_at.strftime('%Y-%m-%d')} の点検）",
        "付け替え: #{counts.fetch('moved', 0)}件",
        "今のまま: #{counts.fetch('kept', 0)}件",
        "要確認: #{counts.fetch('needs_review', 0)}件",
        "失敗した依頼: #{requests.failed.count}件（シリーズ）",
        url
      ].join("\n")
    end
  end
end
