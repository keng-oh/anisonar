module Artists
  # 連名の曲の Spotify トラックから、連名を自動でメンバーに分解する（#78）。
  #
  # Spotify に連名のアーティストは存在せず、トラックの artists に参加者が1人ずつ並ぶ。
  # 連名の名前を区切った断片と、トラックのアーティストが1対1で対応するときだけ分解する。
  # 対応が取れなければ（Spotify に曲が無い、表記が大きく違う、人数が違う）何もせず、管理画面での手作業に残す。
  class JointAutoDecomposer
    Result = Data.define(:status, :members) do
      def decomposed? = status == :decomposed
    end
    Member = Data.define(:name, :spotify_artist_id, :spotify_name, :artist)
    MAX_SONGS = 3

    def self.call(...) = new(...).call

    def initialize(artist:, dry_run: false, client: Spotify::Client.new)
      @artist  = artist
      @dry_run = dry_run
      @client  = client
    end

    # status: :decomposed（dry_run では分解できる見込み）/ :not_found（対応するトラックが無い）/
    #         :skipped（連名の形でない・分解済み）/ :failed（対応は取れたが保存できなかった）
    def call
      return result(:skipped) if @artist.joint?

      @spans = JointNameSplitter.spans(@artist.name)
      return result(:skipped) if @spans.empty?

      candidate_tracks.each do |track|
        pairs = JointCreditMatcher.call(name: @artist.name, track_artists: track["artists"] || [])
        next unless pairs

        members = pairs.map { |text, a| Member.new(name: text, spotify_artist_id: a["id"], spotify_name: a["name"], artist: existing_member(text, a)) }
        return result(:failed, members) unless @dry_run || decompose!(members)

        return result(:decomposed, members)
      end
      result(:not_found)
    end

    private

      def result(status, members = [])
        Result.new(status: status, members: members)
      end

      # 曲が Spotify に紐づいていればそのトラック、無ければ最初の断片と曲名で検索した候補
      def candidate_tracks
        Enumerator.new do |y|
          @artist.songs.includes(:platform_links).limit(MAX_SONGS).each do |song|
            link = song.platform_links.find(&:spotify?)
            if link
              y << @client.get_track(link.platform_track_id)
            else
              # artist:"…" で絞ると、Spotify 側の表記（「アクア (CV: 雨宮 天)」）と違う名前では0件になるため、条件を付けずに検索する
              query = "#{song.title} #{@spans.first.text}"
              @client.search_track(query, limit: Spotify::ArtistMatcher::TRACK_LIMIT)
                     .select { |t| Spotify::ArtistMatcher.same_title?(t["name"], song.title) }
                     .each { |t| y << t }
            end
          end
        end
      end

      def existing_member(text, track_artist)
        by_id = member_candidates.find_by(spotify_artist_id: track_artist["id"])
        return by_id if by_id && !mislinked_joint?(by_id, text)

        member_candidates.find_by(normalized_name: NameNormalizer.call(text))
      end

      def member_candidates
        Artist.where.not(id: @artist.id).where.not(artist_type: :joint)
      end

      # 名前が連名の形（「HYDE × MY FIRST STORY」）で断片（「HYDE」）とも違うのに ID を持つレコードは、
      # 連名の判定が入る前にメンバー1人の ID を誤って付けられたもの。メンバーとしては使わない
      def mislinked_joint?(artist, text)
        JointNameSplitter.call(artist.name).any? && NameNormalizer.credit_key(artist.name) != NameNormalizer.credit_key(text)
      end

      # @return [Boolean] 保存できたか
      def decompose!(members)
        ApplicationRecord.transaction do
          # 連名自身がメンバー1人の ID を持っていることがある（#166 など）。先に外さないとメンバーに付けられない
          @artist.update!(spotify_artist_id: nil) if @artist.spotify_artist_id.present?
          artists = members.map { |m| member_artist!(m) }
          result = Artists::JointDecomposer.call(artist: @artist, members: artists.map { |a| { artist_id: a.id } }, user: User.ai_bot)
          unless result.success?
            Rails.logger.warn "[Artists::JointAutoDecomposer] artist_id=#{@artist.id} #{result.errors.to_sentence}"
            raise ActiveRecord::Rollback
          end
          true
        end || false
      rescue ActiveRecord::RecordInvalid => e
        Rails.logger.warn "[Artists::JointAutoDecomposer] artist_id=#{@artist.id} #{e.message}"
        false
      end

      # 既存のメンバーに Spotify ID が無ければトラックの ID を付ける。無ければ連名の表記の名前で作る
      def member_artist!(member)
        release_mislinked_id!(member)
        artist = member.artist
        if artist
          artist.update!(spotify_artist_id: member.spotify_artist_id) if artist.spotify_artist_id.blank? && !artist.joint?
          return artist
        end

        anime_id = default_anime_id if JointMemberCandidates::CHARACTER_NAME.match?(member.name)
        Artist.create!(
          name:              member.name,
          artist_type:       anime_id ? "character" : "person",
          anime_id:          anime_id,
          spotify_artist_id: member.spotify_artist_id,
          created_by_user:   User.ai_bot,
          updated_by_user:   User.ai_bot
        )
      end

      # 誤ってメンバーの ID を持っている連名の形のレコードから、その ID を外す（正しいメンバーに付け替えるため）
      def release_mislinked_id!(member)
        holder = Artist.where.not(id: member.artist&.id).find_by(spotify_artist_id: member.spotify_artist_id)
        return unless holder && mislinked_joint?(holder, member.name)

        Rails.logger.info "[Artists::JointAutoDecomposer] released spotify_artist_id=#{member.spotify_artist_id} from artist_id=#{holder.id} (#{holder.name})"
        holder.update!(spotify_artist_id: nil)
      end

      def default_anime_id
        @default_anime_id ||= AnimeSong.where(song_id: @artist.songs.select(:id)).pick(:anime_id)
      end
  end
end
