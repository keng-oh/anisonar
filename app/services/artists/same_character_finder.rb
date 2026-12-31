module Artists
  # 表記の違う、同じ作品（同じシリーズを含む）の同じキャラクターを探す。
  #
  # 「甲」「甲（声優A）」「甲 (CV: 声優A)」を同じキャラクターとみなす。かっこの外の名前が同じで、
  # 声優名が食い違わない（1 人でも共通か、どちらかに声優名が無い）ことで判断する。
  # 声優だけが違う「甲（声優A）」と「甲（声優B）」は、別のキャラクターとして扱う（1 件にまとめるのは #224）。
  class SameCharacterFinder
    # 比べるためのキー。voices は名前のかっこの中と voice_of の声優を合わせたもの
    Key = Data.define(:base, :voices) do
      def self.for_name(name, voice_names: [])
        name = name.to_s.strip
        inner = name[JointMemberCandidates::CHARACTER_NAME]
        outer = inner ? name.delete_suffix(inner) : name
        outer, inner = name, nil if outer.blank?

        new(base: NameNormalizer.call(outer), voices: (voices_in(inner) + voice_names.map { |voice| NameNormalizer.call(voice) }).uniq)
      end

      def self.for_artist(artist) = for_name(artist.name, voice_names: artist.voice_actors.map(&:name))

      # 「（声優A、声優B）」は 1 人ずつに分ける
      def self.voices_in(parens)
        return [] unless parens

        text = parens[1..-2]
        (JointNameSplitter.call(text).presence || [ text ]).map { |voice| NameNormalizer.credit_key(voice) }.compact_blank
      end
      private_class_method :voices_in

      def same_character?(other) = base == other.base && !voices_conflict?(other)

      def voices_conflict?(other) = voices.any? && other.voices.any? && !voices.intersect?(other.voices)
    end

    # @param voice_names [Array<String>] 名前のほかに分かっている声優（これから付ける関係の声優など）
    # @param except [Artist, nil] 候補から除くアーティスト（見直しや編集の対象自身）
    def initialize(name:, anime_id:, voice_names: [], except: nil)
      @key    = Key.for_name(name, voice_names:)
      @anime  = Anime.find_by(id: anime_id)
      @except = except
    end

    def same_work_anime_ids
      @same_work_anime_ids ||= @anime&.anime_series_id ? Anime.where(anime_series_id: @anime.anime_series_id).ids : [ @anime&.id ].compact
    end

    def characters
      select_same(Artist.character.where(anime_id: same_work_anime_ids))
    end

    # 取り込みのままの個人のうち、同じ作品の曲を（連名だけの場合も含めて）歌っているもの
    def untouched_people
      singer_ids = Song.where(id: AnimeSong.where(anime_id: same_work_anime_ids).select(:song_id))
      singer_ids = singer_ids.or(Song.where(id: SeriesSong.where(anime_series_id: @anime.anime_series_id).select(:song_id))) if @anime&.anime_series_id
      singer_ids = singer_ids.select(:artist_id)

      people = Artist.person.where(id: singer_ids)
                     .or(Artist.person.where(id: ArtistRelation.credited_in.where(to_artist_id: singer_ids).select(:from_artist_id)))
      select_same(people).select(&:untouched_import?)
    end

    private

      def select_same(artists)
        artists.where.not(id: @except&.id).includes(:voice_actors).order(:id).select { |artist| @key.same_character?(Key.for_artist(artist)) }
      end
  end
end
