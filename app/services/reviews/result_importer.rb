module Reviews
  # n8n の判定を保存し、種類のクラスで検証・適用してタスクを done にする
  class ResultImporter
    def self.call(...) = new(...).call

    def initialize(task, params, user: User.ai_bot)
      @task = task
      @params = params.to_h.deep_stringify_keys
      @user = user
    end

    def call
      @task.update!(
        proposal: @params.except("confidence", "reason", "evidence", "sources"),
        confidence: @params["confidence"].to_s.presence,
        reason: @params["reason"].to_s.presence,
        evidence: @params["evidence"].to_s.presence,
        sources: Array(@params["sources"]).map(&:to_s)
      )
      outcome = apply
      @task.update!(
        status: :done,
        result: outcome.result,
        reason: outcome.reason || @task.reason,
        applied_changes: outcome.applied_changes,
        decided_at: Time.current
      )
      @task
    end

    private

      def apply
        Registry.fetch(@task.kind).apply(@task, @task.proposal.merge("confidence" => @task.confidence, "evidence" => @task.evidence), user: @user)
      rescue => e
        Rails.error.report(e, handled: true, context: { review_task_id: @task.id })
        Outcome.needs_review("適用中にエラー: #{e.class}: #{e.message}".truncate(500))
      end
  end
end
