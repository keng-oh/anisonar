module Reviews
  # アーティストの種別（個人・ユニット・キャラクター）と関係（声優・メンバー）の見直し。
  # 種別は名前の形（かっこの有無）では決めず、n8n が資料を調べた判定を検証して適用する
  class ArtistClassification
    KEY = "artist_classification"
    LABEL = "アーティストの種別と関係"

    ARTIST_TYPES = %w[person unit character].freeze

    # role は関係の相手の立場。相手が関係の from / to のどちらに来るか、相手が取れる種別、
    # 自分（見直す対象）が取れる種別を決める。
    # 相手の種別が 2 つ以上ある立場（メンバー）では、どれかを判定の artist_type で受け取る
    ROLES = {
      "voice_actor" => { relation_type: "voice_of",  counterpart: :from, counterpart_types: %w[person],           self_types: %w[character] },
      "character"   => { relation_type: "voice_of",  counterpart: :to,   counterpart_types: %w[character],        self_types: %w[person] },
      "member"      => { relation_type: "member_of", counterpart: :from, counterpart_types: %w[person character], self_types: %w[unit] },
      "unit"        => { relation_type: "member_of", counterpart: :to,   counterpart_types: %w[unit],             self_types: %w[person character] }
    }.freeze

    # 関係の相手と同名のアーティストが、判定と違う種別でしか登録されていない
    class CounterpartTypeMismatch < StandardError; end

    def self.bulk_targets
      Artist.where.not(artist_type: :joint).unclassified
    end

    def self.payload(task) = Payload.new(task.target).to_h

    def self.apply(task, proposal, user:, force: false)
      new(task.target, proposal, user:, force:).apply
    end

    def initialize(artist, proposal, user:, force:)
      @artist = artist
      @proposal = proposal.to_h.deep_stringify_keys
      @user = user
      @force = force
    end

    def apply
      errors = validation_errors
      return Outcome.needs_review(errors.join(" / ")) if errors.any?

      created = []
      outcome = begin
        apply_in_transaction(created)
      rescue ActiveRecord::RecordInvalid => e
        rolled_back(created, "#{e.record.class.model_name.human} #{e.record.errors.full_messages.join('、')}")
      rescue CounterpartTypeMismatch, Artists::RelationBuilder::Undecided => e
        rolled_back(created, e.message)
      end

      Enqueuer.call(kind: KEY, targets: created, trigger: :import) if created.any?
      outcome
    end

    private

      def apply_in_transaction(created)
        ActiveRecord::Base.transaction do
          before = { "artist_type" => @artist.artist_type, "anime_id" => @artist.anime_id }
          @artist.artist_type = new_artist_type
          @artist.anime_id = new_anime_id if new_artist_type == "character"
          after = { "artist_type" => @artist.artist_type, "anime_id" => @artist.anime_id }
          @artist.save! if @artist.changed?

          retyped = []
          added = relations.filter_map { |relation| add_relation(relation, created, retyped) }

          if before == after && added.empty?
            @artist.update!(classified_at: Time.current)
            next Outcome.new(result: "unchanged", reason: nil, applied_changes: nil)
          end

          @artist.update!(classified_at: Time.current, updated_by_user: @user)
          Outcome.new(result: "applied", reason: nil, applied_changes: {
            "artist" => before.keys.reject { |key| before[key] == after[key] }.to_h { |key| [ key, [ before[key], after[key] ] ] },
            "relations_added" => added,
            "artists_created" => created.map { |a| { "id" => a.id, "name" => a.name, "artist_type" => a.artist_type } },
            "artists_retyped" => retyped
          })
        end
      end

      def rolled_back(created, reason)
        created.clear
        @artist.reload
        Outcome.needs_review("適用できない: #{reason}")
      end

      def new_artist_type = @proposal["artist_type"].to_s

      def new_anime_id = @proposal["anime_id"].presence&.to_i

      def relations = Array(@proposal["relations"]).map { |r| r.to_h.stringify_keys }

      def candidate_anime_ids
        @candidate_anime_ids ||= Payload.new(@artist).candidate_animes.map(&:id)
      end

      def validation_errors
        errors = []
        unless @force
          errors << "確度が high でない（#{@proposal['confidence'].presence || 'なし'}）" unless @proposal["confidence"] == "high"
          errors << "人が最後に編集したアーティスト" if @artist.edited_by_human?
        end
        errors << "根拠が空" if @proposal["evidence"].blank?
        errors << "連名は見直しの対象外" if @artist.joint?
        return errors << "種別が不正（#{new_artist_type.presence || 'なし'}）" unless ARTIST_TYPES.include?(new_artist_type)

        if new_artist_type == "character" && !candidate_anime_ids.include?(new_anime_id)
          errors << "所属アニメが候補に無い（#{new_anime_id || 'なし'}）"
        end
        relations.each { |relation| errors.concat(relation_errors(relation)) }
        errors.concat(duplicate_errors) if errors.empty? && new_artist_type == "character"
        errors
      end

      # 見直す対象が、登録済みのキャラクターの別の表記だった場合。曲と関係を寄せるのは人が行う
      def duplicate_errors
        voices = relations.select { |relation| relation["role"] == "voice_actor" }.map { |relation| relation["name"] }
        Artists::SameCharacterFinder.new(
          name: @artist.name, anime_id: new_anime_id, voice_names: voices + @artist.voice_actors.map(&:name), except: @artist
        ).characters.map { |other| "同じキャラクターとみられる「#{other.name}」（ID: #{other.id}）が登録されている" }
      end

      def relation_errors(relation)
        role = ROLES[relation["role"]]
        label = "関係「#{relation['name']}」"
        return [ "#{label}の立場が不正（#{relation['role']}）" ] unless role
        return [ "#{label}の種類が立場と合わない（#{relation['relation_type']}）" ] if relation["relation_type"].present? && relation["relation_type"] != role[:relation_type]
        return [ "#{label}の名前が空" ] if relation["name"].blank?
        return [ "#{label}は種別「#{new_artist_type}」と結べない" ] unless role[:self_types].include?(new_artist_type)

        type = counterpart_type(relation, role)
        return [ "#{label}の種別が不正（#{relation['artist_type'].presence || 'なし'}）" ] unless type

        if type == "character" && !candidate_anime_ids.include?(counterpart_anime_id(relation))
          return [ "#{label}のキャラクターの所属アニメが候補に無い" ]
        end
        []
      end

      # 相手の種別。判定で受け取る立場なのに、無い・不正なら nil
      def counterpart_type(relation, role)
        types = role[:counterpart_types]
        types.one? ? types.first : relation["artist_type"].presence_in(types)
      end

      # メンバーの所属アニメは、ユニットの判定に付いた anime_id で代用しない（ユニットに所属アニメは無く、根拠にならない）
      def counterpart_anime_id(relation)
        fallback = @proposal["anime_id"] unless relation["role"] == "member"
        (relation["anime_id"].presence || fallback.presence)&.to_i
      end

      # 関係は足すだけで、既存の関係は消さない。足した関係を返す（既にあれば nil）
      def add_relation(relation, created, retyped)
        role = ROLES.fetch(relation["role"])
        type = counterpart_type(relation, role)
        counterpart = Artists::RelationBuilder.resolve(
          name: relation["name"], artist_type: type, anime_id: counterpart_anime_id(relation), user: @user,
          voice_names: relation["role"] == "character" ? [ @artist.name ] : [],
          except: @artist, linked_ids: linked_ids(role), allow_untouched_people: true
        )
        created << counterpart if counterpart.previously_new_record?

        from, to = role[:counterpart] == :from ? [ counterpart, @artist ] : [ @artist, counterpart ]
        record = ArtistRelation.find_or_initialize_by(from_artist: from, to_artist: to, relation_type: role[:relation_type])
        return nil if record.persisted?

        retyped << retype!(counterpart, type, counterpart_anime_id(relation)) if counterpart.artist_type != type
        record.save!
        { "relation_type" => role[:relation_type], "from" => from.name, "to" => to.name }
      end

      # 対象と同じ種類の関係ですでに結びついている相手
      def linked_ids(role)
        related = ArtistRelation.where(relation_type: role[:relation_type])
        role[:counterpart] == :from ? related.where(to_artist: @artist).pluck(:from_artist_id) : related.where(from_artist: @artist).pluck(:to_artist_id)
      end

      # 取り込みのままの個人は、判定に合わせて種別を直す。相手自身の見直しも後で行うので、調査済みにはしない。
      # 編集者も変えない（人が提案を適用したときに「人が編集した」扱いになり、その見直しが自動で適用されなくなるため）。
      # それ以外の同名で種別の違うアーティストは、別人や別の作品のキャラクターかもしれないので結びつけない
      def retype!(counterpart, type, anime_id)
        before = counterpart.artist_type
        unless counterpart.untouched_import?
          registered, expected = [ before, type ].map { |t| I18n.t("enums.artist_type.#{t}") }
          raise CounterpartTypeMismatch, "関係「#{counterpart.name}」は#{expected}と判定されたが、同名の#{registered}が登録されている"
        end

        counterpart.update!(artist_type: type, anime_id: (anime_id if type == "character"))
        { "id" => counterpart.id, "name" => counterpart.name, "artist_type" => [ before, type ] }
      end

      # n8n に渡す判定の材料
      class Payload
        def initialize(artist)
          @artist = artist
        end

        def to_h
          {
            artist: {
              id: @artist.id, name: @artist.name, name_kana: @artist.name_kana, artist_type: @artist.artist_type,
              anime: @artist.anime && anime_json(@artist.anime)
            },
            songs: songs.map { |song| song_json(song) },
            relations: relations_json,
            candidate_animes: candidate_animes.map { |anime| anime_json(anime) }
          }
        end

        # 所属アニメの候補: 曲が紐づくアニメ・シリーズのアニメと、今の所属アニメ。シリーズごとにまとめて並べる
        def candidate_animes
          @candidate_animes ||= begin
            anime_ids = AnimeSong.where(song_id: songs.map(&:id)).distinct.pluck(:anime_id)
            series_ids = SeriesSong.where(song_id: songs.map(&:id)).distinct.pluck(:anime_series_id) +
                         Anime.where(id: anime_ids).where.not(anime_series_id: nil).distinct.pluck(:anime_series_id)
            Anime.where(id: anime_ids + [ @artist.anime_id ].compact).or(Anime.where(anime_series_id: series_ids))
                 .sort_by { |anime| [ anime.anime_series_id || Float::INFINITY, *anime.series_sort_key ] }
          end
        end

        private

          # 連名で歌った曲も材料にする（キャラクターはデュエットの連名だけで歌っていることがある）
          def songs
            @songs ||= Song.where(artist_id: [ @artist.id ] + @artist.joint_credits.ids)
                           .includes(anime_songs: :anime, series_songs: :anime_series).order(:id).to_a
          end

          def song_json(song)
            {
              title: song.title,
              animes: song.anime_songs.map { |link| anime_json(link.anime).merge(song_type: link.song_type) },
              series: song.series_songs.map { |link| { id: link.anime_series_id, name: link.anime_series.name, song_type: link.song_type } }
            }
          end

          def anime_json(anime)
            { id: anime.id, title: anime.title, season: anime.season, season_label: Anime.season_label(anime.season),
              wikipedia_url: anime.wikipedia_url }
          end

          def relations_json
            from = @artist.from_relations.includes(:to_artist).map do |r|
              { relation_type: r.relation_type, direction: "to", name: r.to_artist.name, artist_type: r.to_artist.artist_type }
            end
            to = @artist.to_relations.includes(:from_artist).map do |r|
              { relation_type: r.relation_type, direction: "from", name: r.from_artist.name, artist_type: r.from_artist.artist_type }
            end
            from + to
          end
      end
  end
end
