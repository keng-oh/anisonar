module Artists
  # 関係の相手のアーティストを解決する。
  #
  # - artist_id があればそのアーティスト
  # - 名前なら、同じ正規化名の既存のアーティストを使う（種別が合うものを優先）。無ければ作る
  # - 所属アニメを指定したキャラクターでは、別の作品の同名キャラクターを使わない。
  #   同じシリーズの作品（1期と2期など）にいるものは、同じキャラクターとみなして使う
  class RelationBuilder
    def self.resolve(...) = new(...).resolve

    def initialize(user:, artist_id: nil, name: nil, artist_type: nil, anime_id: nil)
      @artist_id   = artist_id
      @name        = name.to_s.strip
      @artist_type = artist_type.presence || "person"
      @anime_id    = anime_id
      @user        = user
    end

    def resolve
      return Artist.find(@artist_id) if @artist_id.present?

      existing = Artist.where(normalized_name: NameNormalizer.call(@name)).order(:id).to_a
      existing = without_other_works(existing) if @artist_type == "character" && @anime_id.present?
      existing.find { |a| a.artist_type == @artist_type } || existing.first || create
    end

    private

      # 指定したアニメのキャラクターを先頭にし、シリーズの違う作品のキャラクターを除く
      def without_other_works(artists)
        anime = Anime.find_by(id: @anime_id)
        same_work_ids = anime&.anime_series_id ? Anime.where(anime_series_id: anime.anime_series_id).ids : [ anime&.id ]
        artists.reject { |a| a.character? && same_work_ids.exclude?(a.anime_id) }
               .partition { |a| a.anime_id == anime&.id }.flatten
      end

      def create
        Artist.create!(
          name:            @name,
          artist_type:     @artist_type,
          anime_id:        (@anime_id.presence if @artist_type == "character"),
          created_by_user: @user,
          updated_by_user: @user
        )
      end
  end
end
