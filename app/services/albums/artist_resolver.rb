module Albums
  # Spotify のトラックに並ぶアーティストを、既にあるアーティスト（2 人以上なら連名）に寄せる。無ければ作る。
  # 取り込み 1 回につき 1 つ作り、使い回す。
  #
  # トラックの保存に失敗すると、そこで作ったアーティストは巻き戻される。巻き戻ったものを次のトラックで使わないよう、
  # レコードは持ち越さず、そのつど DB から探す（持ち越すのは、取り込みの前からある連名の ID と名前だけ）
  class ArtistResolver
    # トラックのアーティスト 1 人と、それに当たる既存のアーティスト（無ければ nil）
    Member = Data.define(:track_artist, :artist) do
      def spotify_id = track_artist["id"]
      def name = track_artist["name"]
      def credit_keys = [ name, artist&.name ].compact.map { |n| NameNormalizer.credit_key(n) }
    end
    JointCandidate = Data.define(:id, :name, :credit_key)

    # @param user [User] 作ったアーティストの created_by_user にする
    def initialize(anime:, user:)
      @anime = anime
      @user  = user
    end

    # @param track_artists [Array<Hash>] Spotify のトラックの artists（"id" と "name" を持つ）
    # @return [Artist, nil] 既存のアーティスト。何も書き込まない
    def find(track_artists)
      members = members_of(track_artists)
      members.one? ? members.first.artist : find_joint(members)
    end

    # @return [Artist] 見つかったアーティスト（足りない ID は補う）か、新しく作ったもの
    def resolve!(track_artists)
      members = members_of(track_artists)
      return resolve_member!(members.first) if members.one?

      joint = find_joint(members)
      return joint if joint&.joint?

      decompose!(joint || create!(name: members.map(&:name).join("、")), members)
    end

    private

      def members_of(track_artists)
        track_artists.map { |a| Member.new(track_artist: a, artist: find_one(a)) }.uniq { |m| m.artist&.id || m.spotify_id }
      end

      def find_one(track_artist)
        Artist.where.not(spotify_artist_id: nil).find_by(spotify_artist_id: track_artist["id"]) ||
          find_by_name(track_artist["name"]) ||
          find_character(track_artist["name"])
      end

      # Spotify の ID が付いているアーティストは、名前が同じでも別人とみなす（LiSA と LISA など）
      def find_by_name(name)
        artists = Artist.where(spotify_artist_id: nil).where.not(artist_type: :joint).where.not(id: characters_in_other_works).order(:id)
        artists.find_by(normalized_name: NameNormalizer.call(name)) ||
          # NameNormalizer.credit_key と同じ規則（normalized_name は NFKC 済みなので「：」は無い）
          artists.find_by("regexp_replace(normalized_name, 'cv[.:]?', '', 'g') = :key", key: NameNormalizer.credit_key(name))
      end

      def characters_in_other_works
        series_id = @anime.anime_series_id
        Artist.character.where.not(anime_id: series_id ? Anime.where(anime_series_id: series_id).select(:id) : @anime.id)
      end

      # 「アクア」と「アクア（雨宮天）」のような、表記の違う同じキャラクター
      def find_character(name)
        characters = Artists::SameCharacterFinder.new(name:, anime_id: @anime.id).characters
        characters.first if characters.one? && characters.first.spotify_artist_id.nil?
      end

      def find_joint(members)
        find_joint_by_members(members) || find_joint_by_name(members)
      end

      def find_joint_by_members(members)
        ids = members.map { |m| m.artist&.id }
        return if ids.empty? || ids.include?(nil)

        Artist.joint.where(id: ArtistRelation.credited_in.where(from_artist_id: ids.first).select(:to_artist_id))
              .joins(:credit_member_relations).group(:id)
              .having("ARRAY_AGG(artist_relations.from_artist_id ORDER BY artist_relations.from_artist_id) = ARRAY[?]::bigint[]", ids.sort)
              .order(:id).first
      end

      # 突き合わせは候補ごとにクエリを使うことがあるので、全員の名前が入っているものに絞ってから行う
      def find_joint_by_name(members)
        track_artists = members.map(&:track_artist)
        member_keys = members.map(&:credit_keys)

        found = joint_candidates.find do |candidate|
          member_keys.all? { |keys| keys.any? { |key| candidate.credit_key.include?(key) } } &&
            Artists::JointCreditMatcher.call(name: candidate.name, track_artists:)
        end
        found && Artist.find(found.id)
      end

      # 確定済みの連名を、未分解のものより先に見る
      def joint_candidates
        @joint_candidates ||= [ Artist.joint, Artist.unsplit_joint_candidates ].flat_map do |artists|
          artists.order(:id).pluck(:id, :name).map { |id, name| JointCandidate.new(id:, name:, credit_key: NameNormalizer.credit_key(name)) }
        end
      end

      def resolve_member!(member)
        artist = member.artist
        return create!(name: member.name, spotify_artist_id: member.spotify_id) unless artist

        artist.update!(spotify_artist_id: member.spotify_id) if artist.spotify_artist_id.nil?
        artist
      end

      # 種別は毎日の見直しで付け直す。updated_by_user に人を入れると、見直しの結果が自動で適用されなくなるので空にする
      def create!(attributes)
        Artist.create!(artist_type: :person, created_by_user: @user, **attributes)
      end

      def decompose!(joint, members)
        artist_ids = members.map { |m| { artist_id: resolve_member!(m).id } }
        result = Artists::JointDecomposer.call(artist: joint, members: artist_ids, user: @user)
        raise ImportService::TrackError, "連名「#{joint.name}」を作れません: #{result.errors.to_sentence}" unless result.success?

        joint
      end
  end
end
