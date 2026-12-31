module Songs
  class SaveService
    # anime_entries / series_entries:
    #   nil   → 既存の紐付けを触らない
    #   []    → 既存の紐付けを全削除
    #   配列  → 既存と差分マージ（同一 anime/series は song_type の変更のみ更新）
    #
    # additive: true（AI取り込み用）の場合は「無い紐付けの追加」だけを行う。
    # 既存の紐付け・song_type・updated_by_user には触れず、人間による修正をAIが巻き戻さないようにする。
    def self.call(**kwargs)
      new(**kwargs).call
    end

    def initialize(song:, artist_id:, anime_entries:, series_entries:, user:, additive: false)
      @song           = song
      @artist_id      = artist_id
      @anime_entries  = anime_entries
      @series_entries = series_entries
      @user           = user
      @additive       = additive
    end

    def call
      ApplicationRecord.transaction do
        # 見つからないときは nil を入れ、Song の必須の検証でエラーにする
        @song.artist = Artist.find_by(id: @artist_id)
        @song.updated_by_user = @user unless @additive && @song.persisted?

        raise ActiveRecord::Rollback unless @song.save

        reconcile(@song.anime_songs, :anime_id, @anime_entries)
        reconcile(@song.series_songs, :anime_series_id, @series_entries)
      end

      @song
    end

    private

      # links: 曲の紐づけの関連、key: 紐づけ先の外部キー
      def reconcile(links, key, entries)
        return if entries.nil?

        desired  = entries.reject { |e| e[key].blank? }.index_by { |e| e[key].to_i }
        existing = links.index_by(&key)

        (existing.keys - desired.keys).each { |id| existing[id].destroy } unless @additive

        desired.each do |id, entry|
          type = entry[:song_type].presence || "op"
          if (record = existing[id])
            record.update!(song_type: type) unless @additive || record.song_type == type
          else
            links.create!(key => id, song_type: type)
          end
        end
      end
  end
end
