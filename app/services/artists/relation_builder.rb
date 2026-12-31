module Artists
  # 関係の相手のアーティストを解決する。
  #
  # - artist_id があればそのアーティスト
  # - 名前なら、同じ正規化名の既存のアーティストを使う（種別が合うものを優先）。無ければ作る
  # - 所属アニメを指定したキャラクターでは、別の作品の同名キャラクターを使わない。
  #   同じシリーズの作品（1期と2期など）にいるものは、同じキャラクターとみなして使う。
  #   同じ正規化名のキャラクターがいなければ、表記の違う同じキャラクターも探す（SameCharacterFinder）
  class RelationBuilder
    # 候補が 1 件に絞れないなど、どのアーティストを使うか決められない。message はそのまま画面に出す
    class Undecided < StandardError; end

    def self.resolve(...) = new(...).resolve

    # @param voice_names [Array<String>] 相手のキャラクターを演じると分かっている声優
    # @param except [Artist, nil] 表記の違う候補から除くアーティスト（関係を付ける対象自身）
    # @param linked_ids [Array<Integer>] すでに同じ関係で結びついている相手。表記の違う候補が複数あればこれを使う
    # @param allow_untouched_people [Boolean] 表記の違う「取り込みのままの個人」を返してよいか。
    #   種別を直すのは呼び出し側なので、直さない呼び出し元では Undecided にする
    def initialize(user:, artist_id: nil, name: nil, artist_type: nil, anime_id: nil,
                   voice_names: [], except: nil, linked_ids: [], allow_untouched_people: false)
      @artist_id   = artist_id
      @name        = name.to_s.strip
      @artist_type = artist_type.presence || "person"
      @anime_id    = anime_id
      @user        = user
      @voice_names = voice_names
      @except      = except
      @linked_ids  = linked_ids
      @allow_untouched_people = allow_untouched_people
    end

    def resolve
      return Artist.find(@artist_id) if @artist_id.present?

      existing = Artist.where(normalized_name: NameNormalizer.call(@name)).order(:id).to_a
      return existing.find { |a| a.artist_type == @artist_type } || existing.first || create unless character_in_work?

      existing = without_other_works(existing)
      existing.find(&:character?) || pick(finder.characters) || existing.first || untouched_person || create
    end

    private

      def character_in_work? = @artist_type == "character" && @anime_id.present?

      def finder
        @finder ||= SameCharacterFinder.new(name: @name, anime_id: @anime_id, voice_names: @voice_names, except: @except)
      end

      # 指定したアニメのキャラクターを先頭にし、シリーズの違う作品のキャラクターを除く
      def without_other_works(artists)
        artists.reject { |a| a.character? && finder.same_work_anime_ids.exclude?(a.anime_id) }
               .partition { |a| a.anime_id == @anime_id.to_i }.flatten
      end

      def pick(candidates)
        linked = candidates.find { |a| @linked_ids.include?(a.id) }
        return linked || candidates.first if linked || candidates.size <= 1

        list = candidates.map { |a| "#{a.name}（ID: #{a.id}）" }.join("、")
        raise Undecided, "「#{@name}」と同じキャラクターとみられるアーティストが複数いるため、どれか決められません: #{list}"
      end

      def untouched_person
        person = pick(finder.untouched_people)
        return person if person.nil? || @allow_untouched_people || @linked_ids.include?(person.id)

        raise Undecided, "「#{@name}」と同じキャラクターとみられる「#{person.name}」（ID: #{person.id}）が、個人として登録されています。種別をキャラクターに直してから、既存のアーティストとして選んでください"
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
