module Anilist
  # AniList の Media が、その作品のものかを題名と放送年で判定する。
  module MediaMatcher
    def self.match?(anime, media)
      title_match?(anime, media) && year_match?(anime, media)
    end

    def self.title_match?(anime, media)
      keys = ->(titles) { titles.filter_map { |t| NameNormalizer.title_key(t).presence } }
      keys.call([ anime.title, anime.title_en ]).intersect?(keys.call([ *media["title"]&.values, *media["synonyms"] ]))
    end

    # 作品の放送年が分からないときは判定しない。年をまたぐ放送は seasonYear と startDate の年がずれるので、どちらかでよい
    def self.year_match?(anime, media)
      return true if anime.season_year.blank?

      [ media["seasonYear"], media.dig("startDate", "year") ].include?(anime.season_year.to_i)
    end
    private_class_method :title_match?, :year_match?
  end
end
