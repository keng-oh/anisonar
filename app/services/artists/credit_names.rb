module Artists
  # クレジットの名義（「ユイ（LiSA）」など）から、歌っている声優を読み取る。
  module CreditNames
    # voice_of で設定された声優。無ければ名前のかっこの中（複数人は除く）
    # @param voice_actors [Enumerable<Artist>] 名義のアーティストに設定済みの声優。登録の無い名前なら省く
    # @return [Array<Hash>] { name:, id: }（id は Spotify のアーティスト ID。分からなければ nil）
    def self.voice_candidates(name, voice_actors: [])
      return voice_actors.map { |v| { name: v.name, id: v.spotify_artist_id } } if voice_actors.any?
      return [] unless JointMemberCandidates::CHARACTER_NAME.match?(name)

      inner = name[/[(（]([^()（）]+)[)）]\z/, 1].to_s.strip
      return [] if inner.blank? || JointNameSplitter.call(inner).any?

      [ { name: inner, id: nil } ]
    end
  end
end
