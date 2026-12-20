module Reviews
  # 種類のクラスの apply が返す結果。reason は needs_review のときに、どの条件で外れたか
  Outcome = Data.define(:result, :reason, :applied_changes) do
    def self.needs_review(reason) = new(result: "needs_review", reason:, applied_changes: nil)
  end
end
