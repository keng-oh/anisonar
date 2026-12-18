module Reviews
  # 対象ごとに見直しタスクを積み、積んだ件数を返す。処理待ち・処理中のタスクがある対象は飛ばす
  class Enqueuer
    BATCH_SIZE = 1000

    def self.call(...) = new(...).call

    # targets のうち、処理待ち・処理中のタスクが無いもの
    def self.unqueued(targets, kind:)
      targets.where.not(id: ReviewTask.active.where(kind:, target_type: targets.klass.polymorphic_name).select(:target_id))
    end

    def initialize(kind:, targets:, trigger:)
      @kind = Registry.fetch(kind.to_s)::KEY
      @targets = targets
      @trigger = trigger.to_s
    end

    def call
      batches.sum { |batch| enqueue(batch) }
    end

    private

      def batches
        @targets.respond_to?(:find_in_batches) ? @targets.find_in_batches(batch_size: BATCH_SIZE) : Array(@targets).each_slice(BATCH_SIZE)
      end

      def enqueue(targets)
        targets = targets.uniq
        return 0 if targets.empty?

        active = ReviewTask.active.where(kind: @kind, target_type: targets.map { |t| t.class.polymorphic_name }.uniq, target_id: targets.map(&:id))
                           .pluck(:target_type, :target_id).to_set
        now = Time.current
        rows = targets.reject { |target| active.include?([ target.class.polymorphic_name, target.id ]) }.map do |target|
          { kind: @kind, target_type: target.class.polymorphic_name, target_id: target.id, trigger: @trigger,
            status: "pending", created_at: now, updated_at: now }
        end
        return 0 if rows.empty?

        # 同時に積まれたときは部分ユニーク index の衝突で飛ばす（insert_all は ON CONFLICT DO NOTHING）
        ReviewTask.insert_all(rows, returning: %w[id]).rows.size
      end
  end
end
