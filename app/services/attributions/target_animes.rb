module Attributions
  # 付け替え先の候補: シリーズの作品のうち放送が始まっているもの（#106 の点検の「数える作品」と同じ放送前の判定）
  class TargetAnimes
    def self.call(anime_series, today: Date.current)
      anime_series.animes
                  .select { |anime| Anime.season_started?(anime.season, today) }
                  .sort_by { |anime| [ anime.series_order || Float::INFINITY, anime.season.to_s, anime.id ] }
    end
  end
end
