module Reviews
  # 見直しタスクの種類の一覧。種類を足すときは、種類のクラスを作ってここに1行足す。
  # 種類のクラスは KEY / LABEL / bulk_targets / payload(task) / apply(task, proposal, user:, force:) を持つ
  module Registry
    KINDS = [
      ArtistClassification
    ].freeze

    def self.find(key)
      KINDS.find { |kind| kind::KEY == key }
    end

    def self.fetch(key)
      find(key) || raise(ArgumentError, "未知の見直しの種類: #{key}")
    end
  end
end
