module Admin
  module SongsHelper
    # 曲のフォームの紐づけの初期値。submitted が nil なら DB の内容、
    # 配列（空を含む）なら保存に失敗した再表示なので送られた内容から作る。
    # 戻り値は html_safe にしない（ビューで属性値としてエスケープする）
    def anime_entries_json(song, submitted)
      pairs = if submitted.nil?
        song.anime_songs.includes(:anime).map { |as| [ as.anime, as.song_type ] }
      else
        submitted_pairs(Anime, :anime_id, submitted)
      end

      pairs.map { |anime, type| { id: anime.id, title: anime.title, season: season_label(anime.season), song_type: type } }.to_json
    end

    def series_entries_json(song, submitted)
      pairs = if submitted.nil?
        song.series_songs.includes(:anime_series).map { |ss| [ ss.anime_series, ss.song_type ] }
      else
        submitted_pairs(AnimeSeries, :anime_series_id, submitted)
      end

      pairs.map { |series, type| { id: series.id, name: series.name, song_type: type } }.to_json
    end

    private

      # 同じ ID が重なったら後勝ち（SaveService と同じ）。存在しない ID は除く
      def submitted_pairs(model, id_key, entries)
        types = entries.to_h { |e| [ e[id_key].to_i, e[:song_type] ] }
        records = model.where(id: types.keys).index_by(&:id)

        types.filter_map do |id, type|
          [ records[id], AnimeSong.song_types.key?(type) ? type : "op" ] if records[id]
        end
      end
  end
end
