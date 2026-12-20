module Attributions
  # n8n が返した曲ごとの判断（move / keep / unknown）を検証して、紐づけを書き換え、判断の行に結果を記録する。
  # 資料に根拠のある判断だけを n8n 側で move / keep にしている（根拠の無いものは unknown に落とされて届く）
  class DecisionImporter
    TEXT_LIMIT = 1000

    def self.call(...) = new(...).call

    def initialize(request, items, user: User.ai_bot)
      @request = request
      @items = Array(items).map { |item| item.to_h.deep_symbolize_keys }
      @user = user
    end

    # 結果ごとの件数を返す
    def call
      items_by_id = @items.index_by { |item| item[:decision_id].to_i }
      decisions = @request.decisions.pending.includes(:song).to_a
      unknown_ids = items_by_id.keys - decisions.map(&:id)
      Rails.logger.warn "[Attributions::DecisionImporter] request=#{@request.id} unknown decision_ids=#{unknown_ids}" if unknown_ids.any?

      decisions.each do |decision|
        item = items_by_id[decision.id]
        item ? import(decision, item) : settle(decision, :needs_review, reason: "LLM の回答に無い")
      end
      @request.update!(status: :done)
      SummaryNotifier.call_if_finished(@request.data_check_run)

      decisions.map(&:result).tally.slice("moved", "kept", "needs_review").reverse_merge("moved" => 0, "kept" => 0, "needs_review" => 0)
    end

    private

      def import(decision, item)
        case item[:verdict].to_s
        when "move" then move(decision, item)
        when "keep" then settle(decision, :kept, item:)
        else settle(decision, :needs_review, item:)
        end
      end

      def move(decision, item)
        entries = Array(item[:entries]).map { |entry| { anime_id: entry[:anime_id].to_i, song_type: entry[:song_type].to_s } }
        error = entries_error(entries)
        return settle(decision, :needs_review, item:, reason: error) if error

        Reassigner.call(decision, entries, user: @user)
        settle(decision, :moved, item:, to_entries: entries)
      rescue Reassigner::Changed => e
        settle(decision, :needs_review, item:, reason: e.message)
      rescue => e
        Rails.error.report(e, handled: true, context: { attribution_decision_id: decision.id })
        settle(decision, :needs_review, item:, reason: "付け替えに失敗: #{e.class}: #{e.message}")
      end

      def entries_error(entries)
        return "付け替え先が空" if entries.empty?

        invalid_animes = entries.map { |entry| entry[:anime_id] } - target_anime_ids
        return "付け替え先の作品が候補に無い（#{invalid_animes.join(', ')}）" if invalid_animes.any?

        invalid_types = entries.map { |entry| entry[:song_type] } - AnimeSong.song_types.keys
        "種別が不正（#{invalid_types.join(', ')}）" if invalid_types.any?
      end

      def target_anime_ids
        @target_anime_ids ||= TargetAnimes.call(@request.anime_series).map(&:id)
      end

      def settle(decision, result, item: {}, reason: nil, to_entries: [])
        decision.update!(
          result:,
          to_entries: to_entries.map(&:stringify_keys),
          reason: (reason || item[:reason]).to_s.truncate(TEXT_LIMIT).presence,
          evidence: item[:evidence].to_s.truncate(TEXT_LIMIT).presence,
          decided_at: Time.current,
          created_by_user: @user
        )
      end
  end
end
