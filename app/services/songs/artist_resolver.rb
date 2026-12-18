module Songs
  # n8n が抽出した楽曲（artist_name を含む items）を BulkSaveService 用の形式に変換する。
  # アーティストの解決だけでなく、必要なら作成まで行い、常に実在する Artist の id を返す
  # （items 配列内に同じ新規アーティストの曲が複数あっても、作成は1回だけになるようにするため）。
  #
  # 入力 item:  { title:, artist_name:, song_type:, anime_id:（省略可） }
  # 出力 song_data:
  #   {
  #     title:,
  #     artist_id: Integer,
  #     anime_entries: [{ anime_id:, song_type: }] | nil,
  #     series_entries: [{ anime_series_id:, song_type: }] | nil
  #   }
  #
  # anime_id が無い item は、アニメ単体依頼（anime 指定）ならそのアニメに、
  # シリーズ依頼（anime_series 指定）ならシリーズ共通曲として帰属させる。
  #
  # Artist の作成は都度コミットされるため、item 単位で rescue して失敗分だけスキップする。
  # 途中で例外を投げると、作成済みのアーティストだけが曲に紐づかないまま残るため。
  class ArtistResolver
    Result = Data.define(:songs_data, :failed)

    def self.call(**kwargs)
      new(**kwargs).call
    end

    def initialize(items:, anime: nil, anime_series: nil, user: nil, spotify_client: Spotify::Client.new)
      raise ArgumentError, "anime か anime_series のどちらかを指定してください" if anime.nil? && anime_series.nil?

      @items = items
      @anime = anime
      @anime_series = anime_series
      @user = user
      @spotify_client = spotify_client
      @resolved_artists = {}
      @created_artists = []
      @spotify_matches = {}
      @titles_by_artist = items.group_by { |item| normalize(item[:artist_name]) }
                               .transform_values { |group| group.map { |item| item[:title] } }
    end

    def call
      songs_data = []
      failed     = []

      @items.each do |item|
        songs_data << build_song_data(item)
      rescue => e
        Rails.logger.warn "[Songs::ArtistResolver] skip item title=#{item[:title]} artist=#{item[:artist_name]} error=#{e.class}: #{e.message}"
        failed << { item: item, message: "「#{item[:title]}」: アーティストの解決に失敗しました（#{e.message}）" }
      end

      enqueue_reviews
      Result.new(songs_data: songs_data, failed: failed)
    end

    private

      def build_song_data(item)
        artist = resolve_or_create_artist(item[:artist_name])
        anime_id = item[:anime_id].presence&.to_i || @anime&.id

        {
          title:  item[:title],
          artist_id: artist.id,
          anime_entries: anime_id ? [ { anime_id: anime_id, song_type: item[:song_type] } ] : nil,
          series_entries: anime_id ? nil : [ { anime_series_id: @anime_series.id, song_type: item[:song_type] } ]
        }
      end

      # Spotify Artist ID を最優先の重複判定キーとして使う。
      # Spotifyで見つからない場合、またspotify_artist_idで既存Artistが見つからない場合は、
      # 必ずローカルの完全一致テキストマッチも確認してから新規作成を判断する
      # （ローカルの部分一致フォールバックは無関係なアーティストへの誤結合を招くため使わない）。
      # 同一バッチ内で同じアーティストに解決された曲は @resolved_artists でキャッシュし、
      # 重複作成・重複Spotify検索を防ぐ。
      def resolve_or_create_artist(name)
        match = spotify_artist_match(name)
        dedup_key = match ? "spotify:#{match[:id]}" : "name:#{normalize(name)}"

        @resolved_artists[dedup_key] ||=
          (match && Artist.find_by(spotify_artist_id: match[:id])) ||
          find_existing_artist(name) ||
          create_artist(name, spotify_artist_id: match&.fetch(:id, nil))
      end

      # 種別は見直しタスクで資料を調べて付け直すため、ここでは person で作る
      def create_artist(name, spotify_artist_id:)
        artist = Artist.create!(
          name:              name.to_s.strip,
          artist_type:       "person",
          spotify_artist_id: spotify_artist_id,
          created_by_user:   @user,
          updated_by_user:   @user
        )
        @created_artists << artist
        artist
      rescue ActiveRecord::RecordInvalid
        # レースコンディション等で他から先に作成された場合は、それを再取得して使う
        existing = spotify_artist_id && Artist.find_by(spotify_artist_id: spotify_artist_id)
        existing || find_existing_artist(name) || raise
      end

      # 曲の取り込みは見直しの判定を待たない。積めなくても取り込みは失敗にしない
      def enqueue_reviews
        return if @created_artists.empty?

        Reviews::Enqueuer.call(kind: Reviews::ArtistClassification::KEY, targets: @created_artists, trigger: :import)
      rescue => e
        Rails.error.report(e, handled: true, context: { source: "Songs::ArtistResolver" })
      end

      def spotify_artist_match(name)
        key = normalize(name)
        return @spotify_matches[key] if @spotify_matches.key?(key)

        @spotify_matches[key] = fetch_spotify_artist_match(name)
      end

      def fetch_spotify_artist_match(name)
        return nil if name.blank?

        match = Spotify::ArtistMatcher.call(name: name, titles: @titles_by_artist[normalize(name)], client: @spotify_client)
        match && { id: match["id"] }
      rescue Spotify::Client::Error => e
        Rails.logger.warn "[Songs::ArtistResolver] spotify lookup failed name=#{name} error=#{e.message}"
        nil
      end

      # 照合キーは保存時に normalized_name / normalized_name_kana へ格納済みなので完全一致で引く。
      # 以前は正規化した検索語を未正規化の name 列に LIKE していたため、空白を含む名前が
      # 常に取りこぼされて重複レコードが増え続けていた。
      def find_existing_artist(name)
        normalized = normalize(name)
        return nil if normalized.blank?

        Artist.find_by(normalized_name: normalized) ||
          Artist.find_by(normalized_name_kana: normalized)
      end

      def normalize(str)
        NameNormalizer.call(str)
      end
  end
end
